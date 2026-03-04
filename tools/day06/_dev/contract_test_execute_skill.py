import yaml
import rclpy
from rclpy.node import Node
from rclpy.action import ActionClient

from hand_skill_interfaces.action import ExecuteSkill


def _set_if_exists(obj, field_candidates, value):
    for f in field_candidates:
        if hasattr(obj, f):
            setattr(obj, f, value)
            return f
    return None


def _pick_and_set_args(goal, args_dict):
    """
    Robustly set args into ExecuteSkill.Goal even if field name differs.
    Strategy:
      1) If there is any string field other than skill/name -> write YAML string there.
      2) If there is a std_msgs/msg/String field -> write to .data
      3) If there is a uint8[]/sequence<uint8> field -> write bytes
    """
    yaml_str = yaml.safe_dump(args_dict, allow_unicode=True)

    # ROS messages expose this
    try:
        fields = goal.get_fields_and_field_types()  # dict: name -> type_str
    except Exception:
        fields = {}

    # Helper: skip skill field candidates
    skip = {"skill_name", "name", "skill"}

    # 1) Any plain string field
    for fname, ftype in fields.items():
        if fname in skip:
            continue
        if ftype == "string" and hasattr(goal, fname):
            setattr(goal, fname, yaml_str)
            return fname

    # 2) std_msgs/msg/String-like field
    for fname, ftype in fields.items():
        if fname in skip:
            continue
        # type string usually looks like: "std_msgs/msg/String"
        if ftype.endswith("/String") and hasattr(goal, fname):
            msg = getattr(goal, fname)
            if hasattr(msg, "data"):
                msg.data = yaml_str
                setattr(goal, fname, msg)
                return fname + ".data"

    # 3) uint8 sequence field (rare, but handle)
    for fname, ftype in fields.items():
        if fname in skip:
            continue
        if "sequence<uint8" in ftype or ftype in ("uint8[]", "octet[]"):
            if hasattr(goal, fname):
                setattr(goal, fname, list(yaml_str.encode("utf-8")))
                return fname

    # If nothing worked, raise with field dump
    raise RuntimeError(
        "Cannot set args field on ExecuteSkill.Goal. "
        f"Available fields: {fields}"
    )


class ContractTester(Node):
    def __init__(self):
        super().__init__("contract_tester_execute_skill")
        self.client = ActionClient(self, ExecuteSkill, "/robot/execute_skill")

    def wait_server(self, timeout=5.0) -> bool:
        return self.client.wait_for_server(timeout_sec=timeout)

    def send_goal(self, skill_name: str, args: dict, timeout_sec: float = 5.0):
        goal = ExecuteSkill.Goal()

        # set skill name (try common variants)
        f_skill = _set_if_exists(goal, ["skill_name", "name", "skill"], skill_name)
        if f_skill is None:
            # dump fields to help if goal schema is unexpected
            try:
                fields = goal.get_fields_and_field_types()
            except Exception:
                fields = {}
            raise RuntimeError(f"Cannot set skill field. Available fields: {fields}")

        # set args (auto-pick)
        _pick_and_set_args(goal, args)
        # Also set strongly-typed goal fields if keys match (e.g., joint_names/joint_positions/duration_sec)
        for k, v in args.items():
            if hasattr(goal, k):
                setattr(goal, k, v)

        send_future = self.client.send_goal_async(goal)
        rclpy.spin_until_future_complete(self, send_future, timeout_sec=timeout_sec)
        if not send_future.done():
            return False, "SEND_TIMEOUT"

        goal_handle = send_future.result()
        if not goal_handle.accepted:
            return False, "GOAL_REJECTED"

        result_future = goal_handle.get_result_async()
        rclpy.spin_until_future_complete(self, result_future, timeout_sec=timeout_sec)
        if not result_future.done():
            return False, "RESULT_TIMEOUT"

        res = result_future.result().result
        success = getattr(res, "success", True)
        error_code = getattr(res, "error_code", "OK")
        return bool(success), str(error_code)


def main():
    rclpy.init()
    node = ContractTester()

    if not node.wait_server(5.0):
        print("[FAIL] action server not ready")
        node.destroy_node()
        rclpy.shutdown()
        raise SystemExit(1)

    # TODO: 把 "hold" 换成你系统里确实存在且安全的 skill 名
    ok, ec = node.send_goal("hold", {"duration_sec": 0.2}, timeout_sec=5.0)
    print("[TEST1] success-path:", ok, ec)

    ok2, ec2 = node.send_goal("move_to", {"joint_names": ["j0"], "joint_positions": [999.0], "duration_sec": 0.2}, timeout_sec=5.0)
    print("[TEST2] failure-path(move_to out-of-limit):", ok2, ec2)

    node.destroy_node()
    rclpy.shutdown()


if __name__ == "__main__":
    main()
