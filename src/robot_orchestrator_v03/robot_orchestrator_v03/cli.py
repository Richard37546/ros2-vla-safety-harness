from __future__ import annotations
import argparse
import os
import sys
import json
import time
import importlib
import subprocess
from typing import Any, Dict, List, Optional

import rclpy
from rclpy.node import Node
from rclpy.action import ActionClient
from action_msgs.msg import GoalStatusArray
from sensor_msgs.msg import JointState

from .policy import RulePolicy, ModelPolicy
from .metrics_schema import build_report

def _load_yaml(path: str) -> Dict[str, Any]:
    try:
        import yaml  # type: ignore
    except Exception:
        raise RuntimeError("Missing python yaml. Install: apt-get update && apt-get install -y python3-yaml")
    with open(path, "r", encoding="utf-8") as f:
        return yaml.safe_load(f)

def _resolve_action_type(action_name: str) -> str:
    # Uses ros2 CLI, but ROS2CLI_NO_DAEMON should be set by your shell scripts
    out = subprocess.check_output(["ros2", "action", "list", "-t"], text=True)
    for line in out.splitlines():
        # format: /name [pkg/action/Type]
        if line.startswith(action_name + " "):
            left = line.split("[", 1)[1].split("]", 1)[0].strip()
            return left
    raise RuntimeError(f"Cannot resolve action_type for {action_name}. Is the action server running?")

def _import_action_type(type_str: str):
    # type_str: pkg/action/Name
    if "/action/" not in type_str:
        raise ValueError(f"Bad action type string: {type_str}")
    pkg, name = type_str.split("/action/")
    mod = importlib.import_module(f"{pkg}.action")
    return getattr(mod, name)

def _infer_skill_name(workspace: str) -> Optional[str]:
    # best-effort: grep source for goal.skill_name = "xxx"
    try:
        out = subprocess.check_output(
            ["bash", "-lc", f"grep -R \"skill_name\\s*=\\s*['\\\"]\" -n {workspace}/src 2>/dev/null | head -n 1"],
            text=True
        ).strip()
        if not out:
            return None
        # ...: goal.skill_name = "xxx"
        import re
        m = re.search(r"skill_name\\s*=\\s*['\\\"]([^'\\\"]+)['\\\"]", out)
        return m.group(1) if m else None
    except Exception:
        return None

class RegressionNode(Node):
    def __init__(self):
        super().__init__("regression_v03")
        self._state_times: List[float] = []
        self._sub = self.create_subscription(JointState, "/robot/state", self._on_state, 10)
        self._goal_status: Optional[int] = None
        self._action_errors: int = 0

    def _on_state(self, msg: JointState):
        self._state_times.append(time.time())

    def compute_state_hz(self, window_s: float = 2.0) -> Optional[float]:
        if len(self._state_times) < 2:
            return None
        t0 = self._state_times[0]
        t1 = self._state_times[-1]
        dt = max(1e-6, (t1 - t0))
        return (len(self._state_times) - 1) / dt

def _set_goal_fields(goal_obj, skill_name: str, params_json: str) -> Dict[str, Any]:
    """
    Only sets fields if they exist. Returns what was set (for transparency).
    """
    set_map = {}
    fields = {}
    if hasattr(goal_obj, "get_fields_and_field_types"):
        fields = goal_obj.get_fields_and_field_types()

    # common patterns
    for key in ["skill_name", "name", "skill"]:
        if key in fields:
            try:
                setattr(goal_obj, key, skill_name)
                set_map[key] = skill_name
                break
            except Exception:
                pass

    for key in ["params_json", "parameters_json", "params", "parameters"]:
        if key in fields:
            try:
                setattr(goal_obj, key, params_json)
                set_map[key] = params_json
                break
            except Exception:
                pass

    return set_map

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", required=True)
    ap.add_argument("--run-id", required=True)
    ap.add_argument("--policy", choices=["rule", "model"], default=None)
    args = ap.parse_args()

    cfg = _load_yaml(args.config)
    if args.policy is not None:
        cfg["policy"] = args.policy

    workspace = cfg.get("workspace", "/root/ros2_ws_real")
    action_name = cfg.get("action_name", "/robot/execute_skill")
    action_type = cfg.get("action_type", "AUTO")
    if action_type == "AUTO":
        action_type = _resolve_action_type(action_name)

    skill_name = cfg.get("skill_name", "AUTO")
    if skill_name == "AUTO":
        inferred = _infer_skill_name(workspace)
        skill_name = inferred if inferred else "PLEASE_SET_SKILL_NAME"

    guard = cfg.get("guard", {})
    if guard.get("fallback_skill_name", "AUTO") == "AUTO":
        guard["fallback_skill_name"] = skill_name

    # resolved summary for report
    cfg["action_type_resolved"] = action_type
    cfg["skill_name_resolved"] = skill_name

    ActionT = _import_action_type(action_type)

    rclpy.init()
    node = RegressionNode()

    # observe state (real subscribe gate; NOT `ros2 topic echo`)
    t_start_obs = time.time()
    while time.time() - t_start_obs < 2.0 and len(node._state_times) < 2:
        rclpy.spin_once(node, timeout_sec=0.1)

    state_hz = node.compute_state_hz()

    # action client
    client = ActionClient(node, ActionT, action_name)
    if not client.wait_for_server(timeout_sec=float(guard.get("wait_server_timeout_s", 5.0))):
        notes = [f"Action server not available: {action_name}. Bringup must be running."]
        report = build_report(
            workspace=workspace,
            run_id=args.run_id,
            config=cfg,
            state_hz=state_hz,
            action_lat_ms=[],
            counts={"timeouts": 1, "cancels": 0, "action_errors": 1, "exceptions": 0},
            thresholds=cfg.get("thresholds", {}),
            notes=notes,
        )
        out_path = os.path.join(workspace, "metrics", "day05", args.run_id, "metrics_report_v03.json")
        os.makedirs(os.path.dirname(out_path), exist_ok=True)
        with open(out_path, "w", encoding="utf-8") as f:
            json.dump(report, f, indent=2, ensure_ascii=False)
        print(f"[v0.3] report => {out_path}")
        rclpy.shutdown()
        return 2

    # policy slot
    policy_name = cfg.get("policy", "rule")
    if policy_name == "rule":
        policy = RulePolicy(skill_name, cfg.get("params_json", "{}"))
    else:
        policy = ModelPolicy()

    counts = {"timeouts": 0, "cancels": 0, "action_errors": 0, "exceptions": 0}
    lat_ms: List[float] = []
    notes: List[str] = []

    # guards (common layer)
    retry_max = int(guard.get("retry_max", 0))
    backoff = float(guard.get("retry_backoff_s", 0.5))
    min_interval = float(guard.get("min_interval_s", 0.0))
    goal_timeout = float(guard.get("goal_timeout_s", 8.0))
    cancel_after = float(guard.get("cancel_after_s", 0.0))
    fallback_skill = str(guard.get("fallback_skill_name", skill_name))

    last_t = 0.0
    def exec_once(use_fallback: bool) -> bool:
        nonlocal last_t
        now = time.time()
        if min_interval > 0 and (now - last_t) < min_interval:
            time.sleep(min_interval - (now - last_t))
        last_t = time.time()

        try:
            context = {"state_hz": state_hz}
            call = policy.decide(context)
            if use_fallback:
                call.skill_name = fallback_skill

            goal = ActionT.Goal()
            set_map = _set_goal_fields(goal, call.skill_name, call.params_json)
            cfg["goal_fields_set"] = set_map

            t0 = time.time()
            send_fut = client.send_goal_async(goal)
            rclpy.spin_until_future_complete(node, send_fut, timeout_sec=goal_timeout)
            if not send_fut.done():
                counts["timeouts"] += 1
                notes.append("send_goal_async timeout")
                return False

            goal_handle = send_fut.result()
            if goal_handle is None or not goal_handle.accepted:
                counts["action_errors"] += 1
                notes.append("goal rejected by server")
                return False

            # optional cancel (for failure cases)
            if cancel_after > 0:
                time.sleep(cancel_after)
                cancel_fut = goal_handle.cancel_goal_async()
                rclpy.spin_until_future_complete(node, cancel_fut, timeout_sec=goal_timeout)

            res_fut = goal_handle.get_result_async()
            rclpy.spin_until_future_complete(node, res_fut, timeout_sec=goal_timeout)
            if not res_fut.done():
                counts["timeouts"] += 1
                notes.append("get_result_async timeout")
                return False

            t1 = time.time()
            lat_ms.append((t1 - t0) * 1000.0)

            result = res_fut.result()
            # ROS2 action result object usually has: status, result
            status = getattr(result, "status", None)
            if status is not None:
                # action_msgs/GoalStatus: SUCCEEDED=4, CANCELED=5, ABORTED=6
                if int(status) == 5:
                    counts["cancels"] += 1
                    return False
                if int(status) != 4:
                    counts["action_errors"] += 1
                    return False

            # inspect result fields for error_code/success
            inner = getattr(result, "result", None)
            if inner is not None and hasattr(inner, "get_fields_and_field_types"):
                fs = inner.get_fields_and_field_types()
                if "error_code" in fs:
                    ec = int(getattr(inner, "error_code"))
                    if ec != 0:
                        counts["action_errors"] += 1
                        notes.append(f"error_code={ec}")
                        return False
                if "success" in fs:
                    ok = bool(getattr(inner, "success"))
                    if not ok:
                        counts["action_errors"] += 1
                        notes.append("success=false")
                        return False
            return True
        except NotImplementedError as e:
            counts["exceptions"] += 1
            notes.append(str(e))
            return False
        except Exception as e:
            counts["exceptions"] += 1
            notes.append(repr(e))
            return False

    ok = False
    for attempt in range(retry_max + 1):
        ok = exec_once(use_fallback=False)
        if ok:
            break
        if attempt < retry_max:
            time.sleep(backoff)

    # fallback attempt (optional, counts as action_errors if fails)
    if not ok and fallback_skill and fallback_skill != skill_name:
        ok = exec_once(use_fallback=True)

    report = build_report(
        workspace=workspace,
        run_id=args.run_id,
        config=cfg,
        state_hz=state_hz,
        action_lat_ms=lat_ms,
        counts=counts,
        thresholds=cfg.get("thresholds", {}),
        notes=notes,
    )

    out_path = os.path.join(workspace, "metrics", "day05", args.run_id, "metrics_report_v03.json")
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(report, f, indent=2, ensure_ascii=False)

    print(f"[v0.3] policy={policy_name} pass={report['pass']} report => {out_path}")
    rclpy.shutdown()
    return 0 if report["pass"] else 1
