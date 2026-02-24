import time
from typing import List, Optional, Tuple

import rclpy
from rclpy.action import ActionClient
from rclpy.node import Node

from hand_skill_interfaces.action import ExecuteSkill

EC_OK = 0
EC_INVALID_ARG = 1
EC_TIMEOUT = 2
EC_CANCELLED = 3
EC_SAFETY_REJECT = 4
EC_INTERNAL = 5

class RateLimiter:
    def __init__(self, hz: float):
        self.min_dt = 0.0 if hz <= 0 else 1.0 / hz
        self.t_last = 0.0

    def wait(self):
        now = time.time()
        dt = now - self.t_last
        if dt < self.min_dt:
            time.sleep(self.min_dt - dt)
        self.t_last = time.time()

class SkillClient(Node):
    def __init__(self, action_name: str = "/robot/execute_skill"):
        super().__init__("hand_orchestrator")
        self._client = ActionClient(self, ExecuteSkill, action_name)

    def wait_server(self, timeout_sec: float) -> bool:
        return self._client.wait_for_server(timeout_sec=timeout_sec)

    def call_skill(
        self,
        skill_name: str,
        joint_names: Optional[List[str]] = None,
        joint_positions: Optional[List[float]] = None,
        duration_sec: float = 1.0,
        timeout_sec: float = 2.0,
        args_json: str = ""
    ) -> Tuple[bool, int, str, str]:
        goal = ExecuteSkill.Goal()
        goal.skill_name = skill_name
        goal.joint_names = joint_names or []
        goal.joint_positions = joint_positions or []
        goal.duration_sec = float(duration_sec)
        goal.timeout_sec = float(timeout_sec)
        goal.args_json = args_json

        send_future = self._client.send_goal_async(goal)
        rclpy.spin_until_future_complete(self, send_future, timeout_sec=timeout_sec)
        if not send_future.done() or send_future.result() is None:
            return (False, EC_TIMEOUT, "send_goal timeout", "{\"stage\":\"send_goal\"}")

        goal_handle = send_future.result()
        if not goal_handle.accepted:
            return (False, EC_SAFETY_REJECT, "goal rejected by server", "{\"stage\":\"accepted=false\"}")

        res_future = goal_handle.get_result_async()
        rclpy.spin_until_future_complete(self, res_future, timeout_sec=timeout_sec)
        if not res_future.done() or res_future.result() is None:
            try:
                cancel_future = goal_handle.cancel_goal_async()
                rclpy.spin_until_future_complete(self, cancel_future, timeout_sec=0.5)
            except Exception:
                pass
            return (False, EC_TIMEOUT, "result timeout", "{\"stage\":\"wait_result\"}")

        result = res_future.result().result
        return (bool(result.success), int(result.error_code), str(result.error_msg), str(result.detail_json))
