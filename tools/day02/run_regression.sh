#!/usr/bin/env bash
set -euo pipefail

WS="/root/ros2_ws_real"
ART="$WS/artifacts/day02"
MET="$WS/metrics/day02"
TS="$(date +%Y%m%d_%H%M%S)"

BAG_DIR="$ART/bag_day02_$TS"
LOG_SIM="$ART/sim_backend_$TS.log"
LOG_CMD="$MET/commander_$TS.log"
LOG_BAG="$ART/bag_record_$TS.log"
BAG_INFO="$MET/bag_info_$TS.txt"
SUMMARY="$MET/summary.txt"

mkdir -p "$ART" "$MET"

cleanup() {
  set +e
  [[ -n "${PID_BAG:-}" ]] && kill -INT "$PID_BAG" 2>/dev/null
  [[ -n "${PID_CMD:-}" ]] && kill -INT "$PID_CMD" 2>/dev/null
  [[ -n "${PID_SIM:-}" ]] && kill -INT "$PID_SIM" 2>/dev/null
  wait "${PID_BAG:-}" 2>/dev/null
  wait "${PID_CMD:-}" 2>/dev/null
  wait "${PID_SIM:-}" 2>/dev/null
}
trap cleanup EXIT

# ---- 防 conda（尽量清理 conda 的污染）
export PATH="$(echo "$PATH" | tr ':' '\n' | grep -v '^/root/miniconda3/bin$' | paste -sd ':' -)"
unset PYTHONPATH || true
unset CONDA_PREFIX CONDA_DEFAULT_ENV || true
export COLCON_PYTHON_EXECUTABLE=/usr/bin/python3
export AMENT_PYTHON_EXECUTABLE=/usr/bin/python3

# ---- 防 set -u：source 前预定义 + 临时 set +u
export AMENT_TRACE_SETUP_FILES="${AMENT_TRACE_SETUP_FILES:-}"
export COLCON_TRACE="${COLCON_TRACE:-}"

cd "$WS"
rm -rf build install log

set +u
source /opt/ros/humble/setup.bash
set -u

colcon build --cmake-args -DPython3_EXECUTABLE=/usr/bin/python3

set +u
source "$WS/install/setup.bash"
set -u

# ---- 启动节点
ros2 run minloop_cpp sim_backend >"$LOG_SIM" 2>&1 &
PID_SIM=$!
sleep 1
kill -0 "$PID_SIM" || { echo "ERROR: sim_backend exited early. see $LOG_SIM"; exit 1; }

ros2 run minloop_py robot_commander >"$LOG_CMD" 2>&1 &
PID_CMD=$!
sleep 1
kill -0 "$PID_CMD" || { echo "ERROR: robot_commander exited early. see $LOG_CMD"; exit 1; }

# ---- 录 bag：后台运行 + sleep + SIGINT + wait（比 timeout 稳）
ros2 bag record -o "$BAG_DIR" /robot/state /robot/cmd >"$LOG_BAG" 2>&1 &
PID_BAG=$!
sleep 12
kill -INT "$PID_BAG" 2>/dev/null || true
wait "$PID_BAG" 2>/dev/null || true
sleep 1

# ---- 强校验 bag
if [ ! -d "$BAG_DIR" ]; then
  echo "ERROR: bag dir missing: $BAG_DIR"
  echo "---- $LOG_BAG (first 200 lines) ----"
  sed -n '1,200p' "$LOG_BAG" || true
  exit 1
fi
if [ ! -f "$BAG_DIR/metadata.yaml" ]; then
  echo "ERROR: metadata.yaml missing in $BAG_DIR"
  echo "---- $LOG_BAG (first 200 lines) ----"
  sed -n '1,200p' "$LOG_BAG" || true
  exit 1
fi
if ! ls "$BAG_DIR"/*.db3 >/dev/null 2>&1; then
  echo "ERROR: .db3 missing in $BAG_DIR"
  echo "---- $LOG_BAG (first 200 lines) ----"
  sed -n '1,200p' "$LOG_BAG" || true
  exit 1
fi

INFO_TXT="$(ros2 bag info "$BAG_DIR")"
echo "$INFO_TXT" >"$BAG_INFO"
echo "$INFO_TXT" | grep -q "/robot/state" || { echo "ERROR: /robot/state not in bag"; exit 1; }
echo "$INFO_TXT" | grep -q "/robot/cmd"   || { echo "ERROR: /robot/cmd not in bag"; exit 1; }

# ---- 指标：从 commander 日志抓 METRIC_
STATE_HZ="$(grep -Eo 'METRIC_STATE_HZ=[0-9.]+' "$LOG_CMD" | tail -n1 | cut -d= -f2 || true)"
RESP_P50="$(grep -Eo 'METRIC_RESP_MS_P50=([0-9.]+|NA)' "$LOG_CMD" | tail -n1 | cut -d= -f2 || true)"

{
  echo "BAG_DIR=$BAG_DIR"
  echo "METRIC_STATE_HZ=${STATE_HZ:-NA}"
  echo "METRIC_RESP_MS_P50=${RESP_P50:-NA}"
  echo "LOG_SIM=$LOG_SIM"
  echo "LOG_CMD=$LOG_CMD"
  echo "LOG_BAG=$LOG_BAG"
  echo "BAG_INFO=$BAG_INFO"
} | tee "$SUMMARY"

echo "OK: regression done"
