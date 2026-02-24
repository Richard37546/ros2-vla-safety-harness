#include "robot_core_cpp/backend.hpp"
#include "robot_core_cpp/traj_utils.hpp"

#include <cmath>
#include <memory>

namespace robot_core_cpp
{

class SimBackend : public Backend
{
public:
  void reset(const std::vector<std::string> & joint_names) override
  {
    joint_names_ = joint_names;
    pos_.assign(joint_names.size(), 0.0);
  }

  void apply_cmd(const trajectory_msgs::msg::JointTrajectory & cmd) override
  {
    auto target = last_point_aligned(cmd, joint_names_);
    if (target.size() != pos_.size()) {return;}

    for (size_t i = 0; i < pos_.size(); ++i) {
      if (std::isnan(target[i])) {return;}
      pos_[i] = target[i];
    }
  }

  sensor_msgs::msg::JointState get_state(const rclcpp::Time & stamp) override
  {
    sensor_msgs::msg::JointState js;
    js.header.stamp = stamp;
    js.name = joint_names_;
    js.position = pos_;
    return js;
  }

private:
  std::vector<std::string> joint_names_;
  std::vector<double> pos_;
};

std::shared_ptr<Backend> make_sim_backend()
{
  return std::make_shared<SimBackend>();
}

}  // namespace robot_core_cpp
