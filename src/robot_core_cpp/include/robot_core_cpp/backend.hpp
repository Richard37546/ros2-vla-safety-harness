#pragma once

#include <string>
#include <vector>

#include "rclcpp/time.hpp"
#include "sensor_msgs/msg/joint_state.hpp"
#include "trajectory_msgs/msg/joint_trajectory.hpp"

namespace robot_core_cpp
{

class Backend
{
public:
  virtual ~Backend() = default;

  virtual void reset(const std::vector<std::string> & joint_names) = 0;
  virtual void apply_cmd(const trajectory_msgs::msg::JointTrajectory & cmd) = 0;
  virtual sensor_msgs::msg::JointState get_state(const rclcpp::Time & stamp) = 0;
};

}  // namespace robot_core_cpp
