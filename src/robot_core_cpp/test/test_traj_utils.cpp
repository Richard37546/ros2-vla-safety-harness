#include <gtest/gtest.h>

#include "trajectory_msgs/msg/joint_trajectory.hpp"
#include "trajectory_msgs/msg/joint_trajectory_point.hpp"

#include "robot_core_cpp/traj_utils.hpp"

TEST(TrajUtils, LastPointWins) {
  trajectory_msgs::msg::JointTrajectory cmd;
  cmd.joint_names = {"j1"};
  trajectory_msgs::msg::JointTrajectoryPoint p1;
  p1.positions = {1.0};
  trajectory_msgs::msg::JointTrajectoryPoint p2;
  p2.positions = {2.0};
  cmd.points = {p1, p2};

  auto out = robot_core_cpp::last_point_aligned(cmd, {"j1"});
  ASSERT_EQ(out.size(), 1u);
  EXPECT_DOUBLE_EQ(out[0], 2.0);
}

TEST(TrajUtils, NameAligned) {
  trajectory_msgs::msg::JointTrajectory cmd;
  cmd.joint_names = {"j2", "j1"};
  trajectory_msgs::msg::JointTrajectoryPoint p;
  p.positions = {20.0, 10.0}; // j2=20, j1=10
  cmd.points = {p};

  auto out = robot_core_cpp::last_point_aligned(cmd, {"j1", "j2"});
  ASSERT_EQ(out.size(), 2u);
  EXPECT_DOUBLE_EQ(out[0], 10.0); // j1
  EXPECT_DOUBLE_EQ(out[1], 20.0); // j2
}
