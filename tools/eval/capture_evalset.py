#!/usr/bin/env python3
import argparse, json, os, time
from dataclasses import asdict, dataclass
from typing import Any, Dict, List

import rclpy
from rclpy.node import Node
from sensor_msgs.msg import JointState

@dataclass
class Obs:
    t: float
    joint_names: List[str]
    pos: List[float]
    vel: List[float]
    eff: List[float]

class Capture(Node):
    def __init__(self):
        super().__init__("capture_evalset")
        self.last: JointState | None = None
        self.create_subscription(JointState, "/robot/state", self._cb, 10)

    def _cb(self, msg: JointState):
        self.last = msg

    def snapshot(self) -> Obs | None:
        if self.last is None:
            return None
        msg = self.last
        # JointState 可能 vel/eff 为空，做保护
        vel = list(msg.velocity) if len(msg.velocity) == len(msg.position) else [0.0] * len(msg.position)
        eff = list(msg.effort) if len(msg.effort) == len(msg.position) else [0.0] * len(msg.position)
        return Obs(
            t=time.time(),
            joint_names=list(msg.name),
            pos=list(msg.position),
            vel=vel,
            eff=eff,
        )

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--n", type=int, default=30)
    ap.add_argument("--hz", type=float, default=10.0)
    args = ap.parse_args()

    os.makedirs(os.path.dirname(args.out), exist_ok=True)

    rclpy.init()
    node = Capture()

    period = 1.0 / max(args.hz, 1e-6)
    cases = 0

    with open(args.out, "w", encoding="utf-8") as f:
        while rclpy.ok() and cases < args.n:
            rclpy.spin_once(node, timeout_sec=0.2)
            obs = node.snapshot()
            if obs is None:
                continue

            # 这里的 instruction 是“题目”，用来让 policy 选择技能
            # 先用最小集合：wave/hold（后续你可以加 move_to 等）
            instruction = "wave" if (cases % 2 == 0) else "hold"

            rec = {
                "case_id": f"c{cases:04d}",
                "instruction": instruction,
                "obs": asdict(obs),
                "meta": {"source": "live_sample", "hz": args.hz},
            }
            f.write(json.dumps(rec, ensure_ascii=False) + "\n")
            cases += 1
            time.sleep(period)

    node.get_logger().info(f"wrote {cases} cases -> {args.out}")
    node.destroy_node()
    rclpy.shutdown()

if __name__ == "__main__":
    main()
