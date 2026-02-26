#!/usr/bin/env bash
set -euo pipefail

WS="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$WS"

# ---------- 0) 强力清理残留 ----------
set +e
pkill -f robot_core_node 2>/dev/null || true
pkill -f robot_commander 2>/dev/null || true
pkill -f rosbag2_recorder 2>/dev/null || true
pkill -f "ros2 bag record" 2>/dev/null || true
pkill -f "ros2 run robot_core_cpp" 2>/dev/null || true
pkill -f "ros2 run minloop_py" 2>/dev/null || true
set -e

# ---------- 1) 防 conda/miniconda 干扰 ----------
unset CONDA_PREFIX CONDA_DEFAULT_ENV || true
if echo "${PATH:-}" | tr ':' '\n' | grep -q "/root/miniconda3/bin"; then
  export PATH="$(echo "$PATH" | tr ':' '\n' | grep -v "/root/miniconda3/bin" | paste -sd: -)"
fi
export COLCON_PYTHON_EXECUTABLE=/usr/bin/python3
export AMENT_PYTHON_EXECUTABLE=/usr/bin/python3
export Python3_EXECUTABLE=/usr/bin/python3

unset LD_LIBRARY_PATH LD_PRELOAD || true
# ---------- 2) 清理 overlay 污染（关键：你 env.txt 里 ROS_PACKAGE_PATH 已经串到别的 ws 了） ----------
unset AMENT_PREFIX_PATH || true
unset CMAKE_PREFIX_PATH || true
unset COLCON_PREFIX_PATH || true
unset ROS_PACKAGE_PATH || true
unset PYTHONPATH || true

# ---------- 3) source ----------
set +u
source /opt/ros/humble/setup.bash
source "$WS/install/setup.bash"
# keep ROS2 libs, drop conda libs
LD_LIBRARY_PATH="$(echo "${LD_LIBRARY_PATH:-}" | tr ':' '\n' | grep -v '/root/miniconda3' | paste -sd: -)"
export LD_LIBRARY_PATH="/opt/ros/humble/lib:/opt/ros/humble/local/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export ROS_PACKAGE_PATH="$WS/install/share:/opt/ros/humble/share"
set -u

# ---------- 4) “硬锁死”通信层 ----------
export ROS_DOMAIN_ID=0
export ROS_LOCALHOST_ONLY=1
export ROS2CLI_NO_DAEMON=1   # 关键：别再用 daemon（你现在就是 daemon/graph 不可信）

# 自动选 RMW：优先 cyclone（容器里常更稳），没有就用 fastrtps
if [ -f /opt/ros/humble/lib/librmw_cyclonedds_cpp.so ]; then
  export RMW_IMPLEMENTATION=rmw_cyclonedds_cpp
  export CYCLONEDDS_URI='<CycloneDDS><Domain><General><NetworkInterfaceAddress>lo</NetworkInterfaceAddress></General></Domain></CycloneDDS>'
else
  export RMW_IMPLEMENTATION=rmw_fastrtps_cpp
  unset CYCLONEDDS_URI || true
fi

# 清掉可能污染 discovery 的变量（不问你有没有设过，直接清）
unset ROS_DISCOVERY_SERVER || true
unset FASTRTPS_DEFAULT_PROFILES_FILE || true

RUN_ID="$(date +%Y%m%d_%H%M%S)"
ART_DIR="$WS/artifacts/day03/$RUN_ID"
MET_DIR="$WS/metrics/day03/$RUN_ID"
mkdir -p "$ART_DIR" "$MET_DIR"

CORE_LOG="$ART_DIR/core.log"
WAIT_LOG="$ART_DIR/state_waiter.log"
CMD_LOG="$ART_DIR/commander.log"
BAG_LOG="$ART_DIR/bag.log"
BAG_DIR="$ART_DIR/bag_day03"
QOS_YAML="$ART_DIR/qos_overrides.yaml"

# 记录环境（回归证据）
{
  echo "ROS_DOMAIN_ID=$ROS_DOMAIN_ID"
  echo "ROS_LOCALHOST_ONLY=$ROS_LOCALHOST_ONLY"
  echo "ROS2CLI_NO_DAEMON=$ROS2CLI_NO_DAEMON"
  echo "RMW_IMPLEMENTATION=$RMW_IMPLEMENTATION"
  env | egrep 'ROS_|RMW_|FASTRTPS|CYCLONEDDS' || true
} > "$MET_DIR/env.txt"

cleanup() {
  set +e
  pkill -f rosbag2_recorder 2>/dev/null || true
  pkill -f "ros2 bag record" 2>/dev/null || true
  pkill -f robot_commander 2>/dev/null || true
  pkill -f robot_core_node 2>/dev/null || true
}
trap cleanup EXIT

# ---------- 5) 启动 core：优先直接跑二进制（绕开 ros2 run） ----------
CORE_BIN="$WS/install/robot_core_cpp/lib/robot_core_cpp/robot_core_node"
if [ -x "$CORE_BIN" ]; then
  "$CORE_BIN" >"$CORE_LOG" 2>&1 &
else
  echo "[STEP] start core"
  unset LD_PRELOAD CONDA_PREFIX CONDA_DEFAULT_ENV || true
ros2 run robot_core_cpp robot_core_node >"$CORE_LOG" 2>&1 &
fi
sleep 0.5

# ---------- 6) 门禁：用 rclpy 真收 1 条 /robot/state（完全不依赖 ros2 CLI graph） ----------
set +e
/usr/bin/python3 - <<'PY' >"$WAIT_LOG" 2>&1
import os, time, sys, traceback
import rclpy
from rclpy.qos import QoSProfile, ReliabilityPolicy, HistoryPolicy, DurabilityPolicy
from sensor_msgs.msg import JointState

print("ENV RMW_IMPLEMENTATION=", os.environ.get("RMW_IMPLEMENTATION"))
print("ENV ROS_DOMAIN_ID=", os.environ.get("ROS_DOMAIN_ID"))
print("ENV ROS_LOCALHOST_ONLY=", os.environ.get("ROS_LOCALHOST_ONLY"))

try:
    rclpy.init()
    node = rclpy.create_node("state_waiter")
    qos = QoSProfile(
        history=HistoryPolicy.KEEP_LAST,
        depth=10,
        reliability=ReliabilityPolicy.BEST_EFFORT,
        durability=DurabilityPolicy.VOLATILE,
    )
    got = {"ok": False}
    def cb(_msg: JointState):
        got["ok"] = True
    node.create_subscription(JointState, "/robot/state", cb, qos)

    t0 = time.time()
    while time.time() - t0 < 20 and rclpy.ok() and not got["ok"]:
        rclpy.spin_once(node, timeout_sec=0.1)

    node.destroy_node()
    rclpy.shutdown()
    sys.exit(0 if got["ok"] else 1)
except Exception:
    traceback.print_exc()
    sys.exit(2)
PY
RC=$?
set -e
if [ "$RC" -ne 0 ]; then
  echo "FAIL: /robot/state appeared but no messages received (rclpy waiter rc=$RC)" | tee "$MET_DIR/summary.txt"
  echo "--- env.txt ---" | tee -a "$MET_DIR/summary.txt"
  cat "$MET_DIR/env.txt" | tee -a "$MET_DIR/summary.txt"
  echo "--- state_waiter.log ---" | tee -a "$MET_DIR/summary.txt"
  tail -n 120 "$WAIT_LOG" | tee -a "$MET_DIR/summary.txt"
  echo "--- core.log tail ---" | tee -a "$MET_DIR/summary.txt"
  tail -n 200 "$CORE_LOG" | tee -a "$MET_DIR/summary.txt"
  exit 24
fi

# ---------- 7) 启动 commander（同样优先直接跑可执行） ----------
CMD_BIN="$WS/install/minloop_py/lib/minloop_py/robot_commander"
if [ -x "$CMD_BIN" ]; then
  "$CMD_BIN" >"$CMD_LOG" 2>&1 &
else
  ros2 run minloop_py robot_commander >"$CMD_LOG" 2>&1 &
fi
sleep 0.5

# ---------- 8) 录包（如支持 QoS overrides，则强制 best_effort） ----------
BAG_ARGS=()
if ros2 bag record -h 2>&1 | grep -q -- '--qos-profile-overrides-path'; then
  cat > "$QOS_YAML" <<'YAML'
/robot/state:
  history: keep_last
  depth: 10
  reliability: best_effort
  durability: volatile
/robot/state:
  history: keep_last
  depth: 10
  reliability: best_effort
  durability: volatile
YAML
  BAG_ARGS+=(--qos-profile-overrides-path "$QOS_YAML")
fi

echo "[STEP] start rosbag record"
ros2 bag record -o "$BAG_DIR" "${BAG_ARGS[@]}" /robot/state /robot/state >"$BAG_LOG" 2>&1 &
BAG_CLI_PID=$!
sleep 0.5
# Grab the recorder PID (child). Prefer stopping the recorder directly.
REC_PID=$(pgrep -n rosbag2_recorder || true)
echo "[STEP] recording..."
sleep 15
echo "[STEP] stopping rosbag (SIGINT) recorder_pid=${REC_PID:-none} cli_pid=$BAG_CLI_PID"
if [ -n "${REC_PID:-}" ]; then
  kill -SIGINT "$REC_PID" 2>/dev/null || true
else
  kill -SIGINT "$BAG_CLI_PID" 2>/dev/null || true
fi
wait "$BAG_CLI_PID" 2>/dev/null || true

# Wait up to 20s for metadata.yaml to appear (flush)
for _ in $(seq 1 200); do
  [ -f "$BAG_DIR/metadata.yaml" ] && break
  sleep 0.1
done

# ---------- 9) 校验 bag ----------
if [ ! -f "$BAG_DIR/metadata.yaml" ]; then
  echo "FAIL: bag not finalized (no metadata.yaml)" | tee "$MET_DIR/summary.txt"
  tail -n 200 "$BAG_LOG" | tee -a "$MET_DIR/summary.txt"
  exit 30
fi

INFO_BAG="$(ros2 bag info "$BAG_DIR" 2>&1)"
echo "$INFO_BAG" > "$MET_DIR/bag_info.txt"
echo "$INFO_BAG" | grep -q "/robot/state" || { echo "FAIL: /robot/state not in bag" | tee "$MET_DIR/summary.txt"; exit 31; }
echo "$INFO_BAG" | grep -q "/robot/state"   || { echo "FAIL: /robot/state not in bag"   | tee "$MET_DIR/summary.txt"; exit 32; }

echo "PASS: bag finalized + topics present" | tee "$MET_DIR/summary.txt"

set +u
source /opt/ros/humble/setup.bash
source "$(cd "$(dirname "$0")/../.." && pwd)/install/setup.bash"
set -u

