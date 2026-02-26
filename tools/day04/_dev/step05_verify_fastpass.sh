#!/usr/bin/env bash
set -eo pipefail

WS="${WS:-$(git rev-parse --show-toplevel 2>/dev/null || cd "$(dirname "$0")/../.." WS=/root/ros2_ws_realWS=/root/ros2_ws_real pwd)}"
SRC=$WS/src
ART=$WS/artifacts/day04
TS=$(date +%Y%m%d_%H%M%S)
BK=$ART/backups/$TS
LOG=$ART/skill_server_${TS}.log
PIDFILE=$ART/skill_server_latest.pid

mkdir -p "$ART" "$BK" "$WS/tools/day04"

echo "==[0] anti-conda + clean env =="
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
unset PYTHONPATH CONDA_PREFIX CONDA_DEFAULT_ENV CONDA_SHLVL
unset AMENT_PREFIX_PATH CMAKE_PREFIX_PATH COLCON_PREFIX_PATH ROS_PACKAGE_PATH
export COLCON_PYTHON_EXECUTABLE=/usr/bin/python3
export AMENT_PYTHON_EXECUTABLE=/usr/bin/python3
export ROS2CLI_NO_DAEMON=1

echo "==[1] system deps (python3-catkin-pkg, empy) =="
apt-get update -y >/dev/null
apt-get install -y python3-catkin-pkg python3-empy >/dev/null

echo "==[2] source ROS underlay =="
source /opt/ros/humble/setup.bash

echo "==[3] backup pkgs (if exist) =="
cd "$SRC"
[ -d hand_skill_interfaces ] && tar -czf "$BK/hand_skill_interfaces.tgz" hand_skill_interfaces || true
[ -d hand_skill_server ] && tar -czf "$BK/hand_skill_server.tgz" hand_skill_server || true

echo "==[4] ensure hand_skill_interfaces exists and is correct =="
if [ ! -d hand_skill_interfaces ]; then
  ros2 pkg create hand_skill_interfaces --build-type ament_cmake >/dev/null
fi
mkdir -p hand_skill_interfaces/action

cat > hand_skill_interfaces/action/ExecuteSkill.action <<'AEOF'
# Goal
string skill_name
string[] joint_names
float64[] joint_positions
float32 duration_sec
float32 timeout_sec
string args_json
---
# Result
bool success
int32 error_code
string error_msg
string detail_json
---
# Feedback
string status
float32 progress
AEOF

cat > hand_skill_interfaces/package.xml <<'XEOF'
<?xml version="1.0"?>
<package format="3">
  <name>hand_skill_interfaces</name>
  <version>0.0.0</version>
  <description>Action interfaces for hand skills.</description>
  <maintainer email="root@todo.todo">root</maintainer>
  <license>Apache-2.0</license>

  <buildtool_depend>ament_cmake</buildtool_depend>

  <build_depend>rosidl_default_generators</build_depend>
  <exec_depend>rosidl_default_runtime</exec_depend>

  <depend>builtin_interfaces</depend>
  <member_of_group>rosidl_interface_packages</member_of_group>
</package>
XEOF

cat > hand_skill_interfaces/CMakeLists.txt <<'CEOF'
cmake_minimum_required(VERSION 3.8)
project(hand_skill_interfaces)

find_package(ament_cmake REQUIRED)
find_package(rosidl_default_generators REQUIRED)
find_package(builtin_interfaces REQUIRED)

rosidl_generate_interfaces(${PROJECT_NAME}
  "action/ExecuteSkill.action"
  DEPENDENCIES builtin_interfaces
)

ament_export_dependencies(rosidl_default_runtime)
ament_package()
CEOF

echo "==[5] ensure hand_skill_server exists and is ActionServer =="
if [ ! -d hand_skill_server ]; then
  ros2 pkg create hand_skill_server --build-type ament_cmake >/dev/null
fi
mkdir -p hand_skill_server/src hand_skill_server/config

cat > hand_skill_server/config/limits.yaml <<'YEOF'
hand_skill_server:
  ros__parameters:
    joint_limit_min: -2.5
    joint_limit_max:  2.5
YEOF

cat > hand_skill_server/package.xml <<'PXEOF'
<?xml version="1.0"?>
<package format="3">
  <name>hand_skill_server</name>
  <version>0.0.0</version>
  <description>Skill action server translating skills into /robot/cmd.</description>
  <maintainer email="root@todo.todo">root</maintainer>
  <license>Apache-2.0</license>

  <buildtool_depend>ament_cmake</buildtool_depend>

  <depend>rclcpp</depend>
  <depend>rclcpp_action</depend>
  <depend>trajectory_msgs</depend>
  <depend>hand_skill_interfaces</depend>
</package>
PXEOF

cat > hand_skill_server/CMakeLists.txt <<'CSEOF'
cmake_minimum_required(VERSION 3.8)
project(hand_skill_server)

find_package(ament_cmake REQUIRED)
find_package(rclcpp REQUIRED)
find_package(rclcpp_action REQUIRED)
find_package(trajectory_msgs REQUIRED)
find_package(hand_skill_interfaces REQUIRED)

add_executable(skill_server src/skill_server.cpp)
ament_target_dependencies(skill_server
  rclcpp rclcpp_action trajectory_msgs hand_skill_interfaces
)

install(TARGETS skill_server DESTINATION lib/${PROJECT_NAME})
install(DIRECTORY config DESTINATION share/${PROJECT_NAME})

ament_package()
CSEOF

# 最小可用 ActionServer：能看到 /robot/execute_skill，move_to 会发布 /robot/cmd
cat > hand_skill_server/src/skill_server.cpp <<'CPP'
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
    if (dur_sec <= 0) dur_sec = 1.0;
    pt.time_from_start = rclcpp::Duration::from_seconds(dur_sec);
    jt.points.push_back(pt);
    cmd_pub_->publish(jt);
  }

  void execute(const std::shared_ptr<GoalHandle> gh) {
    auto res = std::make_shared<ExecuteSkill::Result>();
    const auto goal = gh->get_goal();

    if (gh->is_canceling()) {
      res->success = false; res->error_code = EC_CANCELLED;
      res->error_msg = "cancelled"; res->detail_json = "{\"stage\":\"pre\"}";
      gh->canceled(res); return;
    }

    if (goal->skill_name == "hold") {
      res->success = true; res->error_code = EC_OK;
      res->detail_json = "{\"skill\":\"hold\"}";
      gh->succeed(res); return;
    }

    if (goal->skill_name == "wave") {
      // 简化版：没有 state 就不生成复杂波形，直接 succeed（Step5 先过 Verify）
      res->success = true; res->error_code = EC_OK;
      res->detail_json = "{\"skill\":\"wave\",\"note\":\"demo stub\"}";
      gh->succeed(res); return;
    }

    // move_to
    if (goal->joint_names.size() != goal->joint_positions.size() || goal->joint_names.empty()) {
      res->success = false; res->error_code = EC_INVALID_ARG;
      res->error_msg = "joint_names/positions mismatch or empty";
      res->detail_json = "{\"required\":\"same length and non-empty\"}";
      gh->abort(res); return;
    }
    for (double v : goal->joint_positions) {
      if (!in_limit(v)) {
        res->success = false; res->error_code = EC_SAFETY_REJECT;
        res->error_msg = "target out of limit";
        res->detail_json = "{\"skill\":\"move_to\"}";
        gh->abort(res); return;
      }
    }

    publish_move_to(goal->joint_names, goal->joint_positions, goal->duration_sec);
    res->success = true; res->error_code = EC_OK;
    res->detail_json = "{\"skill\":\"move_to\"}";
    gh->succeed(res);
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

echo "==[6] clean build/install caches for two pkgs =="
cd "$WS"
rm -rf build/hand_skill_interfaces install/hand_skill_interfaces log/latest_build/hand_skill_interfaces || true
rm -rf build/hand_skill_server      install/hand_skill_server      log/latest_build/hand_skill_server      || true

echo "==[7] build interfaces then server (system python enforced) =="
colcon build --packages-select hand_skill_interfaces --event-handlers console_direct+ \
  --cmake-args -DPython3_EXECUTABLE=/usr/bin/python3
colcon build --packages-select hand_skill_server --event-handlers console_direct+ \
  --cmake-args -DPython3_EXECUTABLE=/usr/bin/python3

echo "==[8] source overlay (do NOT rely on local_setup.*) =="
source "$WS/install/setup.bash" || true
export AMENT_PREFIX_PATH="$WS/install/hand_skill_server:$WS/install/hand_skill_interfaces:$WS/install:${AMENT_PREFIX_PATH:-}"

echo "==[9] verify interface generated =="
ros2 interface show hand_skill_interfaces/action/ExecuteSkill >/dev/null 2>&1 && echo "[OK] interface exists" || (echo "[FAIL] interface not found"; exit 2)

echo "==[10] start server (absolute exec, no ros2 run dependency) =="
BIN="$WS/install/hand_skill_server/lib/hand_skill_server/skill_server"

# 如果之前有 PID，就只杀那个 PID（非常安全，不会误杀你的会话）
if [ -f "$PIDFILE" ]; then
  OLD_PID=$(cat "$PIDFILE" || true)
  if [ -n "${OLD_PID:-}" ] && kill -0 "$OLD_PID" >/dev/null 2>&1; then
    kill "$OLD_PID" >/dev/null 2>&1 || true
    sleep 0.5
  fi
fi

nohup "$BIN" --ros-args --params-file "$WS/src/hand_skill_server/config/limits.yaml" >"$LOG" 2>&1 &
echo $! > "$PIDFILE"
echo "[OK] started PID=$(cat "$PIDFILE")"
sleep 1

echo "==[11] verify /robot/execute_skill is visible (up to 8s) =="
OK=0
for i in 1 2 3 4 5 6 7 8; do
  echo "[wait] $i/8 ..."
  ros2 action list 2>/dev/null | grep -qx "/robot/execute_skill" && OK=1 && break || true
  sleep 1
done

if [ "$OK" -ne 1 ]; then
  echo "[FAIL] action not visible. last log:" >&2
  tail -n 200 "$LOG" >&2
  exit 3
fi

echo ""
echo "=== STEP5 VERIFY PASS ==="
echo "PID: $(cat "$PIDFILE")"
echo "LOG: $LOG"
echo ""
echo "Go Step6 now (new terminal):"
echo "  source /opt/ros/humble/setup.bash"
echo "  source /root/ros2_ws_real/install/setup.bash || true"
echo "  export AMENT_PREFIX_PATH=/root/ros2_ws_real/install/hand_skill_server:/root/ros2_ws_real/install/hand_skill_interfaces:/root/ros2_ws_real/install:\$AMENT_PREFIX_PATH"
echo "  # Step6: run orchestrator / send action goals"
