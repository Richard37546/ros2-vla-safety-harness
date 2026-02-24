import argparse, json, os, time
from datetime import datetime

import rclpy
from rclpy.node import Node
from rclpy.action import ActionClient

from sensor_msgs.msg import JointState
from hand_skill_interfaces.action import ExecuteSkill


def now():
    return datetime.utcnow().isoformat(timespec="seconds") + "Z"


class Suite(Node):
    def __init__(self):
        super().__init__("day06_regression_contract_suite")
        self.client = ActionClient(self, ExecuteSkill, "/robot/execute_skill")
        self._js = None
        self.create_subscription(JointState, "/robot/state", self._on_js, 10)

    def _on_js(self, msg: JointState):
        if self._js is None:
            self._js = msg

    def wait_joint_state(self, timeout_sec=3.0):
        t0 = time.time()
        while time.time() - t0 < timeout_sec and rclpy.ok():
            rclpy.spin_once(self, timeout_sec=0.1)
            if self._js is not None:
                return True
        return False

    def wait_server(self, timeout_sec=5.0):
        return self.client.wait_for_server(timeout_sec=timeout_sec)

    def send(self, skill_name: str, joint_names=None, joint_positions=None, duration_sec=0.2, timeout_sec=5.0):
        goal = ExecuteSkill.Goal()
        # goal fields are known from your C++ server: skill_name, joint_names, joint_positions, duration_sec
        goal.skill_name = skill_name
        if joint_names is not None:
            goal.joint_names = joint_names
        if joint_positions is not None:
            goal.joint_positions = joint_positions
        goal.duration_sec = float(duration_sec)

        f_send = self.client.send_goal_async(goal)
        rclpy.spin_until_future_complete(self, f_send, timeout_sec=timeout_sec)
        if not f_send.done():
            return {"accepted": False, "success": False, "error_code": "SEND_TIMEOUT"}

        gh = f_send.result()
        if not gh.accepted:
            return {"accepted": False, "success": False, "error_code": "GOAL_REJECTED"}

        f_res = gh.get_result_async()
        rclpy.spin_until_future_complete(self, f_res, timeout_sec=timeout_sec)
        if not f_res.done():
            return {"accepted": True, "success": False, "error_code": "RESULT_TIMEOUT"}

        res = f_res.result().result
        success = bool(getattr(res, "success", True))
        ec = getattr(res, "error_code", 0)
        return {"accepted": True, "success": success, "error_code": ec}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    args = ap.parse_args()
    out = args.out
    os.makedirs(out, exist_ok=True)

    run_id = os.environ.get("RUN_ID", "")
    events = []
    tests = []

    rclpy.init()
    node = Suite()

    # Preconditions
    if not node.wait_server(5.0):
        events.append({"ts": now(), "event": "precheck", "ok": False, "detail": "action_server_not_ready"})
        node.destroy_node(); rclpy.shutdown()
        raise SystemExit(2)

    if not node.wait_joint_state(3.0):
        events.append({"ts": now(), "event": "precheck", "ok": False, "detail": "joint_state_not_ready"})
        node.destroy_node(); rclpy.shutdown()
        raise SystemExit(3)

    # TEST1: hold should succeed (no params)
    t1 = node.send("hold", timeout_sec=5.0)
    tests.append({"name": "hold_success", **t1})
    events.append({"ts": now(), "event": "test", "name": "hold_success", **t1})

    # TEST2: move_to out-of-limit should FAIL (safety reject/abort) but should be ACCEPTED
    j0 = node._js.name[0] if node._js and node._js.name else "j0"
    t2 = node.send("move_to", joint_names=[j0], joint_positions=[999.0], duration_sec=0.2, timeout_sec=5.0)
    tests.append({"name": "move_to_out_of_limit", **t2})
    events.append({"ts": now(), "event": "test", "name": "move_to_out_of_limit", **t2})

    node.destroy_node()
    rclpy.shutdown()

    # Write trace.jsonl
    with open(os.path.join(out, "trace.jsonl"), "w", encoding="utf-8") as f:
        for e in events:
            f.write(json.dumps(e, ensure_ascii=False) + "\n")

    # Decide pass criteria:
    # - TEST1 must succeed
    # - TEST2 must be accepted AND must fail (to prove failure-path works)
    pass_ok = (tests[0]["success"] is True) and (tests[1]["accepted"] is True and tests[1]["success"] is False)

    metrics = {
        "run_id": run_id,
        "day": "day06",
        "ts_utc": now(),
        "pass": bool(pass_ok),
        "tests": tests,
    }
    with open(os.path.join(out, "metrics_report_v04.json"), "w", encoding="utf-8") as f:
        json.dump(metrics, f, ensure_ascii=False, indent=2)

    summary = {
        "run_id": run_id,
        "pass": bool(pass_ok),
        "success_tests": sum(1 for t in tests if t["success"]),
        "failed_tests": sum(1 for t in tests if not t["success"]),
        "notes": "TEST2 should fail by design (failure-path).",
    }
    with open(os.path.join(out, "summary_v04.json"), "w", encoding="utf-8") as f:
        json.dump(summary, f, ensure_ascii=False, indent=2)

    print(f"[OK] wrote: {out}/trace.jsonl, metrics_report_v04.json, summary_v04.json (pass={pass_ok})")


if __name__ == "__main__":
    main()
