#!/usr/bin/env bash
set -euo pipefail

WS=~/ros2_day1_ws
ART=$WS/artifacts
BAG=$ART/day1_heartbeat_bag

mkdir -p "$ART"
rm -rf "$BAG"

# 防止 nounset + ROS setup 未定义变量炸脚本
export AMENT_TRACE_SETUP_FILES="${AMENT_TRACE_SETUP_FILES:-}"
export COLCON_TRACE="${COLCON_TRACE:-}"

# 避免 conda 干扰（仅脚本内）
export PATH=$(echo "$PATH" | sed 's|:/root/miniconda3/bin||g' | sed 's|/root/miniconda3/bin:||g')
hash -r

export COLCON_PYTHON_EXECUTABLE=/usr/bin/python3
export AMENT_PYTHON_EXECUTABLE=/usr/bin/python3

source /opt/ros/humble/setup.bash

cleanup() {
  if [[ -n "${PUB_PID:-}" ]]; then kill "$PUB_PID" 2>/dev/null || true; fi
  if [[ -n "${PLAY_PID:-}" ]]; then kill "$PLAY_PID" 2>/dev/null || true; fi
}
trap cleanup EXIT

cd "$WS"
rm -rf build install log

echo "STEP=build"
colcon build --symlink-install --cmake-args -DPython3_EXECUTABLE=/usr/bin/python3
source "$WS/install/setup.bash"

echo "STEP=run_pub"
ros2 run minloop_cpp heartbeat_pub >/tmp/day1_pub.log 2>&1 &
PUB_PID=$!

echo "STEP=bag_record (SIGINT stop)"
# 用 SIGINT 结束录包，保证 rosbag 收尾写文件
timeout -s INT 3s ros2 bag record /heartbeat -o "$BAG" >/tmp/day1_bag_record.log 2>&1 || true

echo "STEP=stop_pub"
kill "$PUB_PID" 2>/dev/null || true
wait "$PUB_PID" 2>/dev/null || true

# 强校验：bag 必须存在且有内容
if [[ ! -d "$BAG" ]]; then
  echo "[FAIL] bag dir not created: $BAG"
  echo "---- /tmp/day1_bag_record.log ----"
  tail -n 120 /tmp/day1_bag_record.log || true
  exit 1
fi

if ! ls "$BAG"/* >/dev/null 2>&1; then
  echo "[FAIL] bag dir empty: $BAG"
  exit 1
fi

echo "STEP=bag_info"
ros2 bag info "$BAG" || true

echo "STEP=bag_play"
ros2 bag play "$BAG" >/tmp/day1_bag_play.log 2>&1 &
PLAY_PID=$!

echo "STEP=watch"
timeout -s INT 10s ros2 run minloop_py heartbeat_watch --ros-args -p target_count:=10

echo "[OK] Day1 regression passed. Bag at: $BAG"
