#!/usr/bin/env python3
import argparse
import base64
import json
import os
import time
from dataclasses import dataclass
from typing import Any, Dict, Optional, Tuple

import requests
from PIL import Image
import io

import rclpy
from rclpy.node import Node
from rclpy.action import ActionClient
from rosidl_runtime_py.utilities import get_message

from hand_skill_interfaces.action import ExecuteSkill


# ----------------- Small data models -----------------
@dataclass
class ActionSpec:
    skill_name: str
    args: Dict[str, Any]
    confidence: float = 1.0


@dataclass
class DecisionTrace:
    run_id: str
    policy: str
    obs_summary: str
    model_latency_ms: Optional[int]
    raw_model_action: Optional[list]
    adapter: Dict[str, Any]
    guardrail: Dict[str, Any]
    fallback: Dict[str, Any]
    chosen_action: Dict[str, Any]
    error: Optional[str] = None


# ----------------- Utilities -----------------
def now_ms() -> int:
    return int(time.time() * 1000)

def ensure_dir(p: str):
    os.makedirs(p, exist_ok=True)

def to_jsonl(path: str, obj: Dict[str, Any]):
    with open(path, "a", encoding="utf-8") as f:
        f.write(json.dumps(obj, ensure_ascii=False) + "\n")

def make_placeholder_image_bytes() -> bytes:
    # A deterministic placeholder image (224x224 gray), so model input is stable even without real camera.
    img = Image.new("RGB", (224, 224), (128, 128, 128))
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return buf.getvalue()

def b64encode_bytes(b: bytes) -> str:
    return base64.b64encode(b).decode("utf-8")


# ----------------- Policy: Rule -----------------
class RulePolicy:
    """A simple deterministic baseline (skill-level)."""
    def __init__(self):
        self._i = 0

    def decide(self, obs_summary: str) -> Tuple[ActionSpec, Dict[str, Any]]:
        # Cycle: hold -> wave -> move_to
        self._i = (self._i + 1) % 3
        if self._i == 0:
            return ActionSpec("hold", {"duration_ms": 500}, confidence=1.0), {"rule": "cycle_hold"}
        if self._i == 1:
            return ActionSpec("wave", {"count": 1}, confidence=1.0), {"rule": "cycle_wave"}
        return ActionSpec("move_to", {"dx": 0.02, "dy": 0.0, "dz": 0.0}, confidence=1.0), {"rule": "cycle_move_to"}


# ----------------- Policy: Model (OpenVLA over REST) -----------------
class OpenVlaRestClient:
    def __init__(self, base_url: str, timeout_s: float):
        self.base_url = base_url.rstrip("/")
        self.timeout_s = timeout_s

    def health(self) -> Dict[str, Any]:
        r = requests.get(f"{self.base_url}/health", timeout=self.timeout_s)
        r.raise_for_status()
        return r.json()

    def act(self, instruction: str, image_b64: str, unnorm_key: Optional[str], do_sample: bool) -> Dict[str, Any]:
        payload = {
            "instruction": instruction,
            "image_b64": image_b64,
            "unnorm_key": unnorm_key,
            "do_sample": do_sample,
            "seed": 0,
        }
        r = requests.post(f"{self.base_url}/act", json=payload, timeout=self.timeout_s)
        r.raise_for_status()
        return r.json()


class OpenVlaAdapter:
    """
    Map raw OpenVLA 7DoF EE delta action -> skill-level ActionSpec.
    raw = [dx,dy,dz,droll,dpitch,dyaw,grip]
    """
    def __init__(self, trans_eps: float, rot_eps: float, grip_eps: float):
        self.trans_eps = trans_eps
        self.rot_eps = rot_eps
        self.grip_eps = grip_eps

    def adapt(self, raw: list) -> Tuple[Optional[ActionSpec], Dict[str, Any], Optional[str]]:
        try:
            dx, dy, dz, droll, dpitch, dyaw, grip = [float(x) for x in raw]
        except Exception as e:
            return None, {"ok": False}, f"raw_action_parse_failed:{e}"

        trans_mag = abs(dx) + abs(dy) + abs(dz)
        rot_mag = abs(droll) + abs(dpitch) + abs(dyaw)

        # Heuristic mapping:
        # 1) very small motion => hold
        if trans_mag < self.trans_eps and rot_mag < self.rot_eps and abs(grip) < self.grip_eps:
            return ActionSpec("hold", {"duration_ms": 500}, confidence=0.6), {
                "ok": True, "map": "hold", "trans_mag": trans_mag, "rot_mag": rot_mag, "grip": grip
            }, None

        # 2) rotation dominant => wave (demo skill)
        if rot_mag >= self.rot_eps and trans_mag < (self.trans_eps * 2):
            return ActionSpec("wave", {"count": 1}, confidence=0.5), {
                "ok": True, "map": "wave", "trans_mag": trans_mag, "rot_mag": rot_mag, "grip": grip
            }, None

        # 3) otherwise => move_to (relative)
        return ActionSpec("move_to", {"dx": dx, "dy": dy, "dz": dz}, confidence=0.5), {
            "ok": True, "map": "move_to", "dx": dx, "dy": dy, "dz": dz, "trans_mag": trans_mag, "rot_mag": rot_mag, "grip": grip
        }, None


class Guardrail:
    """Public-layer guardrail: validate skill-level output; model policy must NOT own safety."""
    def __init__(self, min_conf: float):
        self.min_conf = min_conf

    def validate(self, action: ActionSpec) -> Tuple[bool, Dict[str, Any], Optional[str]]:
        if not action.skill_name:
            return False, {"ok": False}, "empty_skill_name"
        if not isinstance(action.args, dict):
            return False, {"ok": False}, "args_not_dict"
        if action.confidence < self.min_conf:
            return False, {"ok": False, "confidence": action.confidence}, "low_confidence"
        return True, {"ok": True, "confidence": action.confidence}, None


# ----------------- Orchestrator Node -----------------
class Day07Orchestrator(Node):
    def __init__(self, args):
        super().__init__("day07_orchestrator")

        self.run_id = args.run_id
        self.policy_name = args.policy
        self.state_topic = args.state_topic
        self.state_type = args.state_type
        self.model_url = args.model_url
        self.model_timeout_s = args.model_timeout_s
        self.unnorm_key = args.unnorm_key
        self.do_sample = args.do_sample
        self.replay_file = args.replay_file

        # Outputs
        self.run_dir = os.path.join("/root/ros2_ws_real/runs", self.run_id)
        self.trace_path = os.path.join(self.run_dir, "trace", "decision_trace.jsonl")
        self.metrics_path = os.path.join(self.run_dir, "metrics", "metrics.jsonl")
        self.summary_path = os.path.join(self.run_dir, "summary.md")

        ensure_dir(os.path.dirname(self.trace_path))
        ensure_dir(os.path.dirname(self.metrics_path))

        # Action client
        self.action_client = ActionClient(self, ExecuteSkill, "/robot/execute_skill")

        # Policies / components
        self.rule_policy = RulePolicy()
        self.model_client = OpenVlaRestClient(self.model_url, self.model_timeout_s)
        self.adapter = OpenVlaAdapter(trans_eps=args.adapter_trans_eps, rot_eps=args.adapter_rot_eps, grip_eps=args.adapter_grip_eps)
        self.guardrail = Guardrail(min_conf=args.guard_min_conf)

        # Metrics counters
        self.total = 0
        self.sent = 0
        self.success = 0
        self.fallback = 0
        self.model_err = 0
        self.adapter_err = 0
        self.guard_err = 0
        self.lat_sum = 0
        self.lat_n = 0

        # Placeholder image stable
        self.image_b64 = b64encode_bytes(make_placeholder_image_bytes())

        # Live subscription OR replay
        self.StateMsg = None
        if self.replay_file:
            self.get_logger().info(f"[Day07] replay mode: {self.replay_file}")
            self.timer = self.create_timer(args.replay_hz, self._tick_replay)
            self._replay_fp = open(self.replay_file, "r", encoding="utf-8")
        else:
            # dynamic load state msg type
            if not self.state_type:
                raise RuntimeError("state_type is required for live mode (use `ros2 topic info -v /robot/state` to find).")
            self.StateMsg = get_message(self.state_type)
            self.sub = self.create_subscription(self.StateMsg, self.state_topic, self._on_state, 10)
            self.get_logger().info(f"[Day07] live mode: sub {self.state_topic} [{self.state_type}]")

        # Wait action server
        self.get_logger().info("[Day07] waiting for /robot/execute_skill action server...")
        if not self.action_client.wait_for_server(timeout_sec=10.0):
            raise RuntimeError("ExecuteSkill action server not available at /robot/execute_skill")

        # Optional: model health check (only if policy=model)
        if self.policy_name == "model":
            h = self.model_client.health()
            self.get_logger().info(f"[Day07] model /health OK: {h}")

        self.get_logger().info(f"[Day07] started run_id={self.run_id} policy={self.policy_name}")

    def _obs_summary_from_any(self, msg: Any) -> str:
        # Keep it robust: just stringify
        return str(msg)

    def _write_trace(self, tr: DecisionTrace):
        to_jsonl(self.trace_path, tr.__dict__)

    def _write_metrics_tick(self):
        avg_lat = int(self.lat_sum / self.lat_n) if self.lat_n > 0 else None
        to_jsonl(self.metrics_path, {
            "ts_ms": now_ms(),
            "run_id": self.run_id,
            "policy": self.policy_name,
            "total": self.total,
            "sent": self.sent,
            "success": self.success,
            "fallback": self.fallback,
            "model_err": self.model_err,
            "adapter_err": self.adapter_err,
            "guard_err": self.guard_err,
            "avg_model_latency_ms": avg_lat,
        })

    def _fallback_to_rule(self, obs_summary: str, reason: str) -> Tuple[ActionSpec, Dict[str, Any]]:
        self.fallback += 1
        act, meta = self.rule_policy.decide(obs_summary)
        return act, {"reason": reason, "rule_meta": meta}

    def _send_skill(self, action: ActionSpec) -> bool:
        goal = ExecuteSkill.Goal()

        # Try to be compatible with unknown goal field names:
        # common patterns: goal.skill_name / goal.name ; goal.args_json / goal.args
        if hasattr(goal, "skill_name"):
            setattr(goal, "skill_name", action.skill_name)
        elif hasattr(goal, "name"):
            setattr(goal, "name", action.skill_name)

        args_json = json.dumps(action.args, ensure_ascii=False)
        if hasattr(goal, "args_json"):
            setattr(goal, "args_json", args_json)
        elif hasattr(goal, "args"):
            setattr(goal, "args", args_json)

        send_future = self.action_client.send_goal_async(goal)
        rclpy.spin_until_future_complete(self, send_future, timeout_sec=5.0)
        goal_handle = send_future.result()
        if goal_handle is None or not goal_handle.accepted:
            return False

        result_future = goal_handle.get_result_async()
        rclpy.spin_until_future_complete(self, result_future, timeout_sec=10.0)
        res = result_future.result()
        if res is None:
            return False

        # Try to infer success field
        result_msg = res.result
        if hasattr(result_msg, "success"):
            return bool(getattr(result_msg, "success"))
        return True

    def _decide_once(self, obs_summary: str):
        self.total += 1
        model_latency_ms = None
        raw_model_action = None
        adapter_meta = {}
        guard_meta = {}
        fallback_meta = {"triggered": False}
        chosen = None
        err = None

        try:
            if self.policy_name == "rule":
                action, meta = self.rule_policy.decide(obs_summary)
                adapter_meta = {"ok": True, "via": "rule", **meta}
            else:
                # model policy
                instruction = f"perform safe demo action based on state: {obs_summary[:120]}"
                t0 = now_ms()
                out = self.model_client.act(instruction, self.image_b64, self.unnorm_key, self.do_sample)
                model_latency_ms = int(out.get("latency_ms", now_ms() - t0))
                raw_model_action = out.get("action", None)

                if not (isinstance(raw_model_action, list) and len(raw_model_action) == 7):
                    self.model_err += 1
                    action, fb = self._fallback_to_rule(obs_summary, "model_bad_output")
                    fallback_meta = {"triggered": True, **fb}
                else:
                    self.lat_sum += model_latency_ms
                    self.lat_n += 1
                    action, adapter_meta, ad_err = self.adapter.adapt(raw_model_action)
                    if action is None or ad_err:
                        self.adapter_err += 1
                        action, fb = self._fallback_to_rule(obs_summary, f"adapter_failed:{ad_err}")
                        fallback_meta = {"triggered": True, **fb}
                    else:
                        ok, guard_meta, gerr = self.guardrail.validate(action)
                        if not ok:
                            self.guard_err += 1
                            action, fb = self._fallback_to_rule(obs_summary, f"guard_failed:{gerr}")
                            fallback_meta = {"triggered": True, **fb}

            chosen = {"skill_name": action.skill_name, "args": action.args, "confidence": action.confidence}

            # send
            self.sent += 1
            ok = self._send_skill(action)
            if ok:
                self.success += 1

            # trace
            self._write_trace(DecisionTrace(
                run_id=self.run_id,
                policy=self.policy_name,
                obs_summary=obs_summary[:300],
                model_latency_ms=model_latency_ms,
                raw_model_action=raw_model_action,
                adapter=adapter_meta,
                guardrail=guard_meta,
                fallback=fallback_meta,
                chosen_action=chosen,
                error=None,
            ))

        except Exception as e:
            err = str(e)
            # hard fallback
            try:
                action, fb = self._fallback_to_rule(obs_summary, f"exception:{err}")
                chosen = {"skill_name": action.skill_name, "args": action.args, "confidence": action.confidence}
                self.sent += 1
                ok = self._send_skill(action)
                if ok:
                    self.success += 1
                fallback_meta = {"triggered": True, **fb}
            except Exception as e2:
                err = f"{err} | fallback_send_failed:{e2}"

            self._write_trace(DecisionTrace(
                run_id=self.run_id,
                policy=self.policy_name,
                obs_summary=obs_summary[:300],
                model_latency_ms=model_latency_ms,
                raw_model_action=raw_model_action,
                adapter=adapter_meta,
                guardrail=guard_meta,
                fallback=fallback_meta,
                chosen_action=chosen or {},
                error=err,
            ))

        # metrics tick every time
        self._write_metrics_tick()

    def _on_state(self, msg):
        obs = self._obs_summary_from_any(msg)
        self._decide_once(obs)

    def _tick_replay(self):
        line = self._replay_fp.readline()
        if not line:
            self.get_logger().info("[Day07] replay done, writing summary and exiting.")
            self._finalize_summary()
            raise SystemExit(0)
        obj = json.loads(line)
        obs = obj.get("obs_summary", "")
        self._decide_once(obs)

    def _finalize_summary(self):
        avg_lat = int(self.lat_sum / self.lat_n) if self.lat_n > 0 else None
        text = []
        text.append(f"# Day07 Summary ({self.run_id})")
        text.append("")
        text.append(f"- policy: `{self.policy_name}`")
        text.append(f"- total decisions: {self.total}")
        text.append(f"- sent: {self.sent}")
        text.append(f"- success: {self.success}")
        text.append(f"- success_rate: {(self.success / self.sent) if self.sent else 0:.3f}")
        text.append(f"- fallback: {self.fallback}")
        text.append(f"- model_err: {self.model_err}")
        text.append(f"- adapter_err: {self.adapter_err}")
        text.append(f"- guard_err: {self.guard_err}")
        text.append(f"- avg_model_latency_ms: {avg_lat}")
        ensure_dir(os.path.dirname(self.summary_path))
        with open(self.summary_path, "w", encoding="utf-8") as f:
            f.write("\n".join(text) + "\n")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--run-id", required=True)
    ap.add_argument("--policy", choices=["rule", "model"], required=True)

    ap.add_argument("--state-topic", default="/robot/state")
    ap.add_argument("--state-type", default="", help="e.g. hand_interfaces/msg/RobotState (only for live mode)")

    ap.add_argument("--model-url", default="http://127.0.0.1:8008")
    ap.add_argument("--model-timeout-s", type=float, default=2.5)
    ap.add_argument("--unnorm-key", default=None)  # e.g. bridge_orig for BridgeV2; keep None for our demo
    ap.add_argument("--do-sample", action="store_true")

    ap.add_argument("--replay-file", default="", help="JSONL file with {obs_summary:...}. If set, run replay mode.")
    ap.add_argument("--replay-hz", type=float, default=5.0)

    # adapter thresholds
    ap.add_argument("--adapter-trans-eps", type=float, default=0.01)
    ap.add_argument("--adapter-rot-eps", type=float, default=0.03)
    ap.add_argument("--adapter-grip-eps", type=float, default=0.2)

    # guardrail
    ap.add_argument("--guard-min-conf", type=float, default=0.45)

    args = ap.parse_args()

    rclpy.init()
    node = Day07Orchestrator(args)
    try:
        rclpy.spin(node)
    except SystemExit:
        pass
    finally:
        try:
            node._finalize_summary()
        except Exception:
            pass
        node.destroy_node()
        rclpy.shutdown()


if __name__ == "__main__":
    main()
