#!/usr/bin/env bash
set -e
WS="${WS:-$(git rev-parse --show-toplevel 2>/dev/null || cd "$(dirname "$0")/../.." WS=/root/ros2_ws_realWS=/root/ros2_ws_real pwd)}"
CPP=$WS/src/hand_skill_server/src/skill_server.cpp
BK=$WS/artifacts/day04/backups/skill_server_$(date +%Y%m%d_%H%M%S).cpp
mkdir -p "$(dirname "$BK")"

echo "==[0] backup old cpp =="
cp -f "$CPP" "$BK" || true
echo "[OK] backup -> $BK"

echo "==[1] write v0.2 skill_server.cpp (timeout/cancel/feedback) =="
cat > "$CPP" <<'CPP'
#include <chrono>
#include <memory>
#include <string>
#include <thread>
#include <vector>

#include "rclcpp/rclcpp.hpp"
#include "rclcpp_action/rclcpp_action.hpp"
#include "trajectory_msgs/msg/joint_trajectory.hpp"
#include "trajectory_msgs/msg/joint_trajectory_point.hpp"
#include "hand_skill_interfaces/action/execute_skill.hpp"

using namespace std::chrono_literals;
using ExecuteSkill = hand_skill_interfaces::action::ExecuteSkill;
using GoalHandle = rclcpp_action::ServerGoalHandle<ExecuteSkill>;

static constexpr int32_t EC_OK = 0;
static constexpr int32_t EC_INVALID_ARG = 1;
static constexpr int32_t EC_TIMEOUT = 2;
static constexpr int32_t EC_CANCELLED = 3;
static constexpr int32_t EC_SAFETY_REJECT = 4;
static constexpr int32_t EC_INTERNAL = 5;

class SkillServer : public rclcpp::Node {
public:
  SkillServer() : Node("skill_server") {
    joint_limit_min_ = declare_parameter<double>("joint_limit_min", -2.5);
    joint_limit_max_ = declare_parameter<double>("joint_limit_max",  2.5);

    cmd_pub_ = create_publisher<trajectory_msgs::msg::JointTrajectory>("/robot/cmd", 10);

    server_ = rclcpp_action::create_server<ExecuteSkill>(
      this, "/robot/execute_skill",
      std::bind(&SkillServer::on_goal, this, std::placeholders::_1, std::placeholders::_2),
      std::bind(&SkillServer::on_cancel, this, std::placeholders::_1),
      std::bind(&SkillServer::on_accept, this, std::placeholders::_1)
    );

    RCLCPP_INFO(get_logger(), "SkillServer UP: /robot/execute_skill");
  }

private:
  rclcpp_action::GoalResponse on_goal(const rclcpp_action::GoalUUID&,
                                     std::shared_ptr<const ExecuteSkill::Goal> goal) {
    if (goal->skill_name != "move_to" && goal->skill_name != "hold" && goal->skill_name != "wave") {
      RCLCPP_WARN(get_logger(), "Reject unknown skill: %s", goal->skill_name.c_str());
      return rclcpp_action::GoalResponse::REJECT;
    }
    return rclcpp_action::GoalResponse::ACCEPT_AND_EXECUTE;
  }

  rclcpp_action::CancelResponse on_cancel(const std::shared_ptr<GoalHandle>) {
    return rclcpp_action::CancelResponse::ACCEPT;
  }

  void on_accept(const std::shared_ptr<GoalHandle> gh) {
    std::thread([this, gh](){ execute(gh); }).detach();
  }

  bool in_limit(double v) const { return v >= joint_limit_min_ && v <= joint_limit_max_; }

  void publish_move_to(const std::vector<std::string>& names,
                       const std::vector<double>& pos,
                       double dur_sec) {
    trajectory_msgs::msg::JointTrajectory jt;
    jt.joint_names = names;
    trajectory_msgs::msg::JointTrajectoryPoint pt;
    pt.positions = pos;
    if (dur_sec <= 0.0) dur_sec = 1.0;
    pt.time_from_start = rclcpp::Duration::from_seconds(dur_sec);
    jt.points.push_back(pt);
    cmd_pub_->publish(jt);
  }

  void fail_abort(const std::shared_ptr<GoalHandle>& gh, int32_t code,
                  const std::string& msg, const std::string& detail) {
    auto res = std::make_shared<ExecuteSkill::Result>();
    res->success = false;
    res->error_code = code;
    res->error_msg = msg;
    res->detail_json = detail;
    gh->abort(res);
  }

  void succeed(const std::shared_ptr<GoalHandle>& gh, const std::string& detail) {
    auto res = std::make_shared<ExecuteSkill::Result>();
    res->success = true;
    res->error_code = EC_OK;
    res->error_msg = "";
    res->detail_json = detail;
    gh->succeed(res);
  }

  void canceled(const std::shared_ptr<GoalHandle>& gh, const std::string& detail) {
    auto res = std::make_shared<ExecuteSkill::Result>();
    res->success = false;
    res->error_code = EC_CANCELLED;
    res->error_msg = "cancelled";
    res->detail_json = detail;
    gh->canceled(res);
  }

  void execute(const std::shared_ptr<GoalHandle> gh) {
    const auto goal = gh->get_goal();
    auto fb = std::make_shared<ExecuteSkill::Feedback>();

    // 统一 timeout：<=0 则默认 2s
    double timeout = goal->timeout_sec <= 0.0 ? 2.0 : goal->timeout_sec;
    auto t_start = now();

    // hold：立即成功
    if (goal->skill_name == "hold") {
      fb->status = "hold"; fb->progress = 1.0f;
      gh->publish_feedback(fb);
      succeed(gh, "{\"skill\":\"hold\"}");
      return;
    }

    // wave：用 sleep 模拟 1.5s 执行，可取消/可超时
    if (goal->skill_name == "wave") {
      const int steps = 15;
      for (int i = 0; i < steps; ++i) {
        if (gh->is_canceling()) { canceled(gh, "{\"skill\":\"wave\",\"stage\":\"cancel\"}"); return; }
        if ((now() - t_start).seconds() > timeout) {
          fail_abort(gh, EC_TIMEOUT, "timeout", "{\"skill\":\"wave\",\"stage\":\"timeout\"}");
          return;
        }
        fb->status = "wave"; fb->progress = float(i + 1) / float(steps);
        gh->publish_feedback(fb);
        std::this_thread::sleep_for(100ms);
      }
      succeed(gh, "{\"skill\":\"wave\"}");
      return;
    }

    // move_to：参数校验 + 安全拒绝
    if (goal->joint_names.size() != goal->joint_positions.size() || goal->joint_names.empty()) {
      fail_abort(gh, EC_INVALID_ARG, "joint_names/positions mismatch or empty",
                 "{\"skill\":\"move_to\",\"stage\":\"validate\"}");
      return;
    }
    for (double v : goal->joint_positions) {
      if (!in_limit(v)) {
        fail_abort(gh, EC_SAFETY_REJECT, "target out of limit",
                   "{\"skill\":\"move_to\",\"stage\":\"safety\"}");
        return;
      }
    }

    // 发布 cmd（真实系统这里会驱动后端）
    double dur = goal->duration_sec <= 0.0 ? 1.0 : goal->duration_sec;
    publish_move_to(goal->joint_names, goal->joint_positions, dur);

    // 用 dur 模拟“执行过程”，支持 cancel/timeout/feedback
    int steps = (int)(dur / 0.1);
    if (steps < 1) steps = 1;
    for (int i = 0; i < steps; ++i) {
      if (gh->is_canceling()) { canceled(gh, "{\"skill\":\"move_to\",\"stage\":\"cancel\"}"); return; }
      if ((now() - t_start).seconds() > timeout) {
        fail_abort(gh, EC_TIMEOUT, "timeout", "{\"skill\":\"move_to\",\"stage\":\"timeout\"}");
        return;
      }
      fb->status = "move_to"; fb->progress = float(i + 1) / float(steps);
      gh->publish_feedback(fb);
      std::this_thread::sleep_for(100ms);
    }

    succeed(gh, "{\"skill\":\"move_to\"}");
  }

  rclcpp_action::Server<ExecuteSkill>::SharedPtr server_;
  rclcpp::Publisher<trajectory_msgs::msg::JointTrajectory>::SharedPtr cmd_pub_;
  double joint_limit_min_;
  double joint_limit_max_;
};

int main(int argc, char** argv) {
  rclcpp::init(argc, argv);
  rclcpp::spin(std::make_shared<SkillServer>());
  rclcpp::shutdown();
  return 0;
}
CPP

echo "==[2] build hand_skill_server only (anti-conda) =="
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
unset PYTHONPATH CONDA_PREFIX CONDA_DEFAULT_ENV CONDA_SHLVL
unset AMENT_PREFIX_PATH CMAKE_PREFIX_PATH COLCON_PREFIX_PATH ROS_PACKAGE_PATH
export COLCON_PYTHON_EXECUTABLE=/usr/bin/python3
export AMENT_PYTHON_EXECUTABLE=/usr/bin/python3
source /opt/ros/humble/setup.bash
cd "$WS"
rm -rf build/hand_skill_server install/hand_skill_server log/latest_build/hand_skill_server || true
colcon build --packages-select hand_skill_server --event-handlers console_direct+ \
  --cmake-args -DPython3_EXECUTABLE=/usr/bin/python3

echo "==[3] restart server (absolute exec) =="
BIN="$WS/install/hand_skill_server/lib/hand_skill_server/skill_server"
pkill -f "$BIN" >/dev/null 2>&1 || true
nohup "$BIN" --ros-args --params-file "$WS/src/hand_skill_server/config/limits.yaml" >/tmp/skill_server.log 2>&1 &
sleep 1
echo "[OK] server restarted. log: /tmp/skill_server.log"
