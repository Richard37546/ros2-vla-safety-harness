#include <chrono>
#include <mutex>
#include <string>
#include <vector>
#include "rclcpp/rclcpp.hpp"
#include "sensor_msgs/msg/joint_state.hpp"
#include "trajectory_msgs/msg/joint_trajectory.hpp"

using namespace std::chrono_literals;

class SimBackend : public rclcpp::Node
{
public:
  SimBackend();

private:
  void on_timer_();
  void on_cmd_(const trajectory_msgs::msg::JointTrajectory::SharedPtr msg);

  rclcpp::Publisher<sensor_msgs::msg::JointState>::SharedPtr pub_state_;
  rclcpp::Subscription<trajectory_msgs::msg::JointTrajectory>::SharedPtr sub_cmd_;
  rclcpp::TimerBase::SharedPtr timer_;

  std::mutex mu_;
  double cur_{0.0};
  double tarject_{0.0};
  rclcpp::Time last_cmd_time_;
};

SimBackend::SimBackend()
: Node("sim_backend")
{
  pub_state_ = this->create_publisher<sensor_msgs::msg::JointState>("/robot/state", 10);
  sub_cmd_ = this->create_subscription<trajectory_msgs::msg::JointTrajectory>(
    "/robot/cmd", 10, std::bind(
      &SimBackend::on_cmd_, this,
      std::placeholders::_1));

  last_cmd_time_ = this->now();

  timer_ = this->create_wall_timer(100ms, std::bind(&SimBackend::on_timer_, this));
}

void SimBackend::on_cmd_(const trajectory_msgs::msg::JointTrajectory::SharedPtr msg)
{
  if (msg->points.empty()) {
    RCLCPP_WARN(this->get_logger(), "cmd received but points is empty");
    return;
  }
  const auto & pt = msg->points.back();
  if (pt.positions.empty()) {
    RCLCPP_WARN(this->get_logger(), "cmd received but positions is empty");
    return;
  }
  std::lock_guard<std::mutex> lk(mu_);
  tarject_ = pt.positions[0];
  last_cmd_time_ = this->now();
}
void SimBackend::on_timer_()
{
  double cur, tarject;
  {
    std::lock_guard<std::mutex> lk(mu_);
    cur_ = cur_ + 0.2 * (tarject_ - cur_);
    cur = cur_;
    tarject = tarject_;
  }
  sensor_msgs::msg::JointState st;
  st.header.stamp = this->now();
  st.name = {"joint1"};
  st.position = {cur};
  pub_state_->publish(st);
  (void)tarject;
}

int main(int argc, char ** argv)
{
  rclcpp::init(argc, argv);
  rclcpp::spin(std::make_shared<SimBackend>());
  rclcpp::shutdown();
  return 0;
}
