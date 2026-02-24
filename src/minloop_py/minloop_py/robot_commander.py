import time
import math

import rclpy
from rclpy.node import Node

from sensor_msgs.msg import JointState
from trajectory_msgs.msg import JointTrajectory, JointTrajectoryPoint


class RobotCommander(Node):
    def __init__(self):
        super().__init__('robot_commander')

        self.pub_cmd = self.create_publisher(JointTrajectory, '/robot/cmd', 10)
        self.sub_state = self.create_subscription(JointState, '/robot/state', self.on_state, 10)

        self.timer = self.create_timer(1.0, self.on_timer)

        self.state_count = 0
        self.t0 = time.time()
        self.target = 0.0
        self.last_cmd_t = None
        self.waiting_for_reach = False
        self.latencies = []

    def on_timer(self):
        self.target = 0.5 if self.target < 0.25 else 0.0

        msg = JointTrajectory()
        msg.joint_names = ['joint1']

        pt = JointTrajectoryPoint()
        pt.positions = [float(self.target)]
        pt.time_from_start.sec = 0
        pt.time_from_start.nanosec = 0
        msg.points = [pt]

        self.pub_cmd.publish(msg)

        self.last_cmd_t = time.time()
        self.waiting_for_reach = True

        self.get_logger().info(f'CMD target = {self.target:.3f} t = {self.last_cmd_t:.3f}')

    def on_state(self, st: JointState):
        now = time.time()
        self.state_count += 1

        elapsed = now - self.t0
        hz = self.state_count / elapsed if elapsed > 1e-6 else 0.0

        pos = float(st.position[0]) if st.position else float('nan')

        if self.waiting_for_reach and self.last_cmd_t is not None:
            if math.isfinite(pos) and abs(pos - self.target) < 0.02:
                dt = now - self.last_cmd_t
                self.latencies.append(dt)
                self.waiting_for_reach = False
                self.get_logger().info(
                    f"REACHED target={self.target:.3f} pos={pos:.3f} dt={dt * 1000:.1f}ms"
                )
        if self.state_count % 20 == 0:
            self.get_logger().info(f'STATE_HZ approx={hz:.2f}')


def main():
    rclpy.init()
    node = RobotCommander()
    try:
        rclpy.spin(node)
    except KeyboardInterrupt:
        pass
    finally:
        elapsed = time.time() - node.t0
        hz = node.state_count / elapsed if elapsed > 1e-6 else 0.0
        if node.latencies:
            ms = [x * 1000.0 for x in node.latencies]
            ms.sort()
            p50 = ms[len(ms) // 2]
            node.get_logger().info(f'METRIC_STATE_HZ={hz:.2f}')
            node.get_logger().info(f'METRIC_RESP_MS_P50={p50:.1f}')
        else:
            node.get_logger().info(f'METRIC_STATE_HZ={hz:.2f}')
            node.get_logger().info('METRIC_RESP_MS_P50=NA')
        node.destroy_node()
        rclpy.shutdown()


if __name__ == '__main__':
    main()
