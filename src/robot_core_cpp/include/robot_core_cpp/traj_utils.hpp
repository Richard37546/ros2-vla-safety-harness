#pragma once

#include <limits>
#include <string>
#include <unordered_map>
#include <vector>

#include "trajectory_msgs/msg/joint_trajectory.hpp"

namespace robot_core_cpp
{

inline std::vector<double> last_point_aligned(
  const trajectory_msgs::msg::JointTrajectory & cmd,
  const std::vector<std::string> & joint_names_ref)
{

  if (cmd.points.empty()) {return {};}

  const auto & last = cmd.points.back();

  if (cmd.joint_names.empty()) {
    return last.positions;
  }

  std::unordered_map<std::string, size_t> idx;
  for (size_t i = 0; i < cmd.joint_names.size(); ++i) {
    idx[cmd.joint_names[i]] = i;
  }

  std::vector<double> out;
  out.reserve(joint_names_ref.size());

  for (const auto & name : joint_names_ref) {
    auto it = idx.find(name);
    out.push_back(
      it == idx.end() ? std::numeric_limits<double>::quiet_NaN() :
      last.positions[it->second]);
  }
  return out;
}

}  // namespace robot_core_cpp
