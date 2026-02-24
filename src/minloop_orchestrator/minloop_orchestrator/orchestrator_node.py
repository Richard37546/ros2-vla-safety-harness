from __future__ import annotations
import os
import json
import time
import yaml
from typing import Any, Dict, Optional, Tuple

import rclpy
from rclpy.node import Node
from rclpy.action import ActionClient

from hand_skill_interfaces.action import ExecuteSkill

from rosidl_runtime_py.convert import message_to_ordereddict

from .contract import Observation, Action, DecisionTrace, GuardrailEvent, now_ts
from .guardrails import GuardrailConfig, CircuitBreaker, RateLimiter, with_guardrails

# --------- Policy stubs ----------
class RulePolicy:
    def suggest(self, obs: Observation) -> Tuple[Action, str, float]:
        # Minimal deterministic policy for Day6.
        # NOTE: replace "noop" with a real safe skill in your system.
        act = Action(skill_name="noop", args={"duration_sec": 0.2})
        return act, "rule: fixed noop", 0.9

class ModelPolicyStub:
    def suggest(self, obs: Observation) -> Tuple[Action, str, float]:
        # placeholder for Day7 OpenVLA
        act = Action(skill_name="noop", args={"duration_sec": 0.2})
        return act, "model_stub: noop", 0.5

def _set_if_exists(obj, candidates, value) -> Optional[str]:
    for c in candidates:
        if hasattr(obj, c):
            setattr(obj, c, value)
            return c
    return None

class Orchestrator(Node):
    def __init__(self):
        super().__init__("minloop_orchestrator_v04")

        # params
        self.declare_parameter("run_dir", "")
        self.declare_parameter("run_id", "")
        self.declare_parameter("episodes", 5)
        self.declare_parameter("use_model_policy", False)

        self.run_dir = self.get_parameter("run_dir").get_parameter_value().string_value
        self.run_id = self.get_parameter("run_id").get_parameter_value().string_value
        self.episodes = int(self.get_parameter("episodes").value)
        self.use_model_policy = bool(self.get_parameter("use_model_policy").value)

        if not self.run_dir or not self.run_id:
            raise RuntimeError("run_dir/run_id must be provided")

        os.makedirs(self.run_dir, exist_ok=True)
        self.trace_path = os.path.join(self.run_dir, "trace.jsonl")
        self.metrics_path = os.path.join(self.run_dir, "metrics_report_v04.json")

        # state subscription (type unknown => subscribe with AnyMsg is hard; we assume /robot/state is a normal ROS msg)
        # You should replace the import if you know the exact type.
        # For robustness we use 'create_subscription' with a generic message type isn't supported.
        # So here we rely on you having /robot/state type in your workspace and replace STATE_MSG below.
        #
        # QUICK FIX: set STATE_MSG to the actual message class, e.g.:
        # from hand_skill_interfaces.msg import RobotState as STATE_MSG
        #
        try:
            from hand_skill_interfaces.msg import RobotState as STATE_MSG  # type: ignore
        except Exception:
            # fallback: user must fix this import once they know the actual type
            raise RuntimeError(
                "Cannot import hand_skill_interfaces.msg.RobotState. "
                "Please edit orchestrator_node.py and set STATE_MSG to your actual /robot/state msg type."
            )

        self.last_state: Optional[Dict[str, Any]] = None
        self.create_subscription(STATE_MSG, "/robot/state", self._on_state, 10)

        # action client
        self.client = ActionClient(self, ExecuteSkill, "/robot/execute_skill")

        # policies
        self.rule_policy = RulePolicy()
        self.model_policy = ModelPolicyStub()

        # guardrails
        self.gcfg = GuardrailConfig(rate_hz=2.0, timeout_sec=5.0, max_retries=1, circuit_break_fail_n=3)
        self.breaker = CircuitBreaker(self.gcfg.circuit_break_fail_n)
        self.rate_limiter = RateLimiter(self.gcfg.rate_hz)

        # metrics counters
        self.success = 0
        self.fail = 0

    def _on_state(self, msg):
        try:
            d = message_to_ordereddict(msg)
        except Exception:
            d = {"raw": str(msg)}
        d["__ts__"] = time.time()
        self.last_state = d

    def _wait_ready(self, timeout_sec=5.0) -> bool:
        start = time.time()
        while rclpy.ok() and time.time() - start < timeout_sec:
            if self.last_state is not None:
                break
            rclpy.spin_once(self, timeout_sec=0.1)
        if self.last_state is None:
            return False

        if not self.client.wait_for_server(timeout_sec=timeout_sec):
            return False
        return True

    def _execute_action(self, act: Action) -> Tuple[bool, str, Dict[str, Any]]:
        # build goal with field adaptation
        goal = ExecuteSkill.Goal()

        f_skill = _set_if_exists(goal, ["skill_name", "name", "skill"], act.skill_name)
        if f_skill is None:
            return False, "GOAL_FIELD_MISSING_SKILL", {}

        yaml_str = yaml.safe_dump(act.args, allow_unicode=True)
        f_args = _set_if_exists(goal, ["args", "args_yaml", "params_yaml", "yaml", "arguments"], act.args)
        if f_args is None:
            f_args = _set_if_exists(goal, ["args_yaml", "params_yaml", "yaml", "arguments"], yaml_str)
        if f_args is None:
            return False, "GOAL_FIELD_MISSING_ARGS", {}

        send_fut = self.client.send_goal_async(goal)
        rclpy.spin_until_future_complete(self, send_fut, timeout_sec=self.gcfg.timeout_sec)
        if not send_fut.done():
            return False, "SEND_TIMEOUT", {}

        gh = send_fut.result()
        if not gh.accepted:
            return False, "GOAL_REJECTED", {}

        res_fut = gh.get_result_async()
        rclpy.spin_until_future_complete(self, res_fut, timeout_sec=self.gcfg.timeout_sec)
        if not res_fut.done():
            return False, "RESULT_TIMEOUT", {}

        res = res_fut.result().result
        success = bool(getattr(res, "success", True))
        error_code = str(getattr(res, "error_code", "OK"))
        extra = {"result": str(res)}
        return success, error_code, extra

    def _classify_responsibility(self, ok: bool, ec: str) -> str:
        # Simple deterministic mapping for Day6
        if ec in ("SYSTEM_NO_STATE", "SYSTEM_NO_ACTION_SERVER"):
            return "system_error"
        if ec in ("GOAL_REJECTED", "GOAL_FIELD_MISSING_SKILL", "GOAL_FIELD_MISSING_ARGS"):
            return "policy_error"
        if ec.endswith("TIMEOUT") or ec in ("RESULT_TIMEOUT", "SEND_TIMEOUT"):
            return "execution_error"
        if ok:
            return "policy_error"  # doesn't matter on success; keep stable
        return "execution_error"

    def run(self):
        # readiness gate
        if not self._wait_ready(timeout_sec=6.0):
            # write a minimal metrics report for traceability
            out = {"pass": False, "error": "SYSTEM_NOT_READY", "success": 0, "fail": 0}
            with open(self.metrics_path, "w", encoding="utf-8") as f:
                json.dump(out, f, ensure_ascii=False, indent=2, sort_keys=True)
            raise RuntimeError("SYSTEM_NOT_READY: missing /robot/state or action server")

        history = []
        for step in range(self.episodes):
            # ensure we have state
            if self.last_state is None:
                ok, ec, extra = False, "SYSTEM_NO_STATE", {}
                responsibility = "system_error"
                obs = Observation(task_text="day06_v04_episode", state_digest={"missing": True}, history=history)
                act_dict = {"skill_name": "", "args": {}}
                guard_events = []
            else:
                obs = Observation(
                    task_text="day06_v04_episode",
                    state_digest=self.last_state,
                    history=history[-5:],
                )
                if self.use_model_policy:
                    act, rationale, conf = self.model_policy.suggest(obs)
                else:
                    act, rationale, conf = self.rule_policy.suggest(obs)

                # fallback always uses rule policy
                def _fallback_exec():
                    act2, _, _ = self.rule_policy.suggest(obs)
                    return self._execute_action(act2)

                def _exec():
                    return self._execute_action(act)

                ok, ec, extra, ginfo = with_guardrails(
                    fn_execute=_exec,
                    cfg=self.gcfg,
                    breaker=self.breaker,
                    rate_limiter=self.rate_limiter,
                    fallback=_fallback_exec,
                )

                responsibility = self._classify_responsibility(ok, ec)
                guard_events = []
                for name in ["rate_limit", "retry", "fallback", "circuit_breaker"]:
                    detail = ginfo.get(name, {})
                    triggered = bool(detail.get("triggered", False)) if isinstance(detail, dict) else False
                    if name == "retry":
                        triggered = detail.get("attempts", 1) > 1
                    if name == "fallback":
                        triggered = detail.get("used", False)
                    if name == "circuit_breaker":
                        triggered = detail.get("opened", False)
                    guard_events.append(GuardrailEvent(name=name, triggered=triggered, detail=detail).__dict__)

                act_dict = {"skill_name": act.skill_name, "args": act.args}

            if ok:
                self.success += 1
            else:
                self.fail += 1

            trace = DecisionTrace(
                run_id=self.run_id,
                case_id=f"case_{step:03d}",
                step_id=step,
                ts=now_ts(),
                observation_summary=obs.summary(),
                proposed_action=act_dict,
                rationale=rationale if self.last_state is not None else "no_state",
                confidence=float(conf) if self.last_state is not None else 0.0,
                guardrail_events=guard_events,
                outcome={"success": bool(ok), "error_code": ec, "responsibility": responsibility},
            )
            with open(self.trace_path, "a", encoding="utf-8") as f:
                f.write(trace.to_json() + "\n")

            history.append({"step": step, "ok": ok, "ec": ec})

            self.get_logger().info(f"[step {step}] ok={ok} ec={ec} resp={responsibility}")
            rclpy.spin_once(self, timeout_sec=0.1)

        # metrics report
        report = {
            "pass": (self.fail == 0),
            "success": self.success,
            "fail": self.fail,
            "episodes": self.episodes,
            "run_id": self.run_id,
            "trace_path": self.trace_path,
        }
        with open(self.metrics_path, "w", encoding="utf-8") as f:
            json.dump(report, f, ensure_ascii=False, indent=2, sort_keys=True)

def main():
    rclpy.init()
    node = Orchestrator()
    try:
        node.run()
    finally:
        node.destroy_node()
        rclpy.shutdown()

if __name__ == "__main__":
    main()
