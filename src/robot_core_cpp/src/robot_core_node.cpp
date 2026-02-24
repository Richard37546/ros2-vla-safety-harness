#include <chrono>
#include <memory>
#include <vector>

#include "rclcpp/rclcpp.hpp"
#include "sensor_msgs/msg/joint_state.hpp"
#include "trajectory_msgs/msg/joint_trajectory.hpp"

#include "robot_core_cpp/backend.hpp"

// 声明工厂函数（定义在 sim_backend.cpp 里）
namespace robot_core_cpp {std::shared_ptr<Backend> make_sim_backend();}

class RobotCoreNode : public rclcpp::Node
{
public:
  RobotCoreNode()
  : Node("robot_core_node")
  {
    joint_names_ = this->declare_parameter<std::vector<std::string>>(
      "joint_names", std::vector<std::string>{"joint1", "joint2"});
    state_rate_hz_ = this->declare_parameter<double>("state_rate_hz", 50.0);

    backend_ = robot_core_cpp::make_sim_backend();
    backend_->reset(joint_names_);

    RCLCPP_INFO(this->get_logger(), "robot_core_node started, state_rate_hz=%.2f", state_rate_hz_);

    state_pub_ = this->create_publisher<sensor_msgs::msg::JointState>("/robot/state", rclcpp::SensorDataQoS());

    cmd_sub_ = this->create_subscription<trajectory_msgs::msg::JointTrajectory>(
      "/robot/cmd", 10,
      std::bind(&RobotCoreNode::on_cmd, this, std::placeholders::_1));

    auto period = std::chrono::duration<double>(1.0 / state_rate_hz_);
    timer_ = this->create_wall_timer(
      std::chrono::duration_cast<std::chrono::nanoseconds>(period),
      std::bind(&RobotCoreNode::on_timer, this));
  }

private:
  void on_cmd(const trajectory_msgs::msg::JointTrajectory::SharedPtr msg)
  {
    backend_->apply_cmd(*msg);
  }

  void on_timer()
  {
    auto now = this->get_clock()->now();
    static int seq = 0;
    ++seq;
    if (seq % 50 == 0) {
      RCLCPP_INFO(
        this->get_logger(), "timer tick seq=%d sub=%zu", seq, state_pub_->get_subscription_count());
    }
    state_pub_->publish(backend_->get_state(now));
  }

  std::vector<std::string> joint_names_;
  double state_rate_hz_{50.0};

  std::shared_ptr<robot_core_cpp::Backend> backend_;

  rclcpp::Publisher<sensor_msgs::msg::JointState>::SharedPtr state_pub_;
  rclcpp::Subscription<trajectory_msgs::msg::JointTrajectory>::SharedPtr cmd_sub_;
  rclcpp::TimerBase::SharedPtr timer_;
};

int main(int argc, char ** argv)
{
  rclcpp::init(argc, argv);
  rclcpp::spin(std::make_shared<RobotCoreNode>());
  rclcpp::shutdown();
  return 0;
}
