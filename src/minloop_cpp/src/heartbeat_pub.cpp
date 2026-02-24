#include <chrono>
#include <memory>
#include "rclcpp/rclcpp.hpp"
#include "std_msgs/msg/string.hpp"
using namespace std::chrono_literals;

class HeartbeatPub : public rclcpp::Node
{
public:
  HeartbeatPub()
  : Node("heartbeat_pub")
  {
    pub_ = this->create_publisher<std_msgs::msg::String>("/heartbeat", 10);
    timer_ = this->create_wall_timer(500ms, std::bind(&HeartbeatPub::on_timer, this));
    RCLCPP_INFO(this->get_logger(), "heartbeat_pub started (no publish yet)");
  }

private:
  void on_timer()
  {
    static int64_t seq = 0;
    const auto now_ns = this->get_clock()->now().nanoseconds();
    std_msgs::msg::String msg;
    msg.data = std::to_string(seq) + "|" + std::to_string(now_ns);
    pub_->publish(msg);
    if (seq % 10 == 0) {
      RCLCPP_INFO(this->get_logger(), "publish:%s", msg.data.c_str());
    }
    ++seq;
  }
  rclcpp::Publisher<std_msgs::msg::String>::SharedPtr pub_;
  rclcpp::TimerBase::SharedPtr timer_;
};
int main(int argc, char ** argv)
{
  rclcpp::init(argc, argv);
  rclcpp::spin(std::make_shared<HeartbeatPub>());
  rclcpp::shutdown();
  return 0;
}
