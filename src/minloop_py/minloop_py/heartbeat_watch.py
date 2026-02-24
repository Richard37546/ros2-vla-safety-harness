import rclpy
from rclpy.node import Node
from std_msgs.msg import String


class HeartbeatWatch(Node):
    def __init__(self):
        super().__init__('heartbeat_watch')
        self.target_count = int(self.declare_parameter('target_count', 10).value)
        self.count = 0
        self.sub = self.create_subscription(String, '/heartbeat', self.cb, 10)
        self.get_logger().info('heartbeat_watch started')

    def cb(self, msg: String):
        self.count += 1
        if self.count == 1:
            self.get_logger().info("first message received")
        if self.count >= self.target_count:
            self.get_logger().info(f"reached target_count={self.target_count}, exiting")
            rclpy.shutdown()


def main():
    rclpy.init()
    node = HeartbeatWatch()
    rclpy.spin(node)
    node.destroy_node()
    rclpy.shutdown()


if __name__ == '__main__':
    main()
