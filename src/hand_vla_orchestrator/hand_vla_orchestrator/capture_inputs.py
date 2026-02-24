#!/usr/bin/env python3
import argparse
import json
import os
import time

import rclpy
from rclpy.node import Node
from rosidl_runtime_py.utilities import get_message


def ensure_dir(p: str):
    os.makedirs(p, exist_ok=True)


class Capture(Node):
    def __init__(self, topic: str, type_str: str, out: str, n: int):
        super().__init__("day07_capture")
        self.topic = topic
        self.type_str = type_str
        self.out = out
        self.n = n
        self.i = 0

        ensure_dir(os.path.dirname(out))
        self.Msg = get_message(type_str)
        self.sub = self.create_subscription(self.Msg, topic, self.cb, 10)
        self.get_logger().info(f"capturing {n} msgs from {topic} [{type_str}] -> {out}")

    def cb(self, msg):
        obj = {"ts_ms": int(time.time()*1000), "obs_summary": str(msg)}
        with open(self.out, "a", encoding="utf-8") as f:
            f.write(json.dumps(obj, ensure_ascii=False) + "\n")
        self.i += 1
        if self.i >= self.n:
            self.get_logger().info("capture done.")
            raise SystemExit(0)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--topic", default="/robot/state")
    ap.add_argument("--type", required=True, help="e.g. hand_interfaces/msg/RobotState")
    ap.add_argument("--out", required=True)
    ap.add_argument("-n", type=int, default=50)
    args = ap.parse_args()

    rclpy.init()
    node = Capture(args.topic, args.type, args.out, args.n)
    try:
        rclpy.spin(node)
    except SystemExit:
        pass
    finally:
        node.destroy_node()
        rclpy.shutdown()


if __name__ == "__main__":
    main()
