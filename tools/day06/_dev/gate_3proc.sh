#!/usr/bin/env bash
set -euo pipefail

source /root/ros2_ws_real/tools/day06/common_env.sh
sanitize_env

echo "[CHECK] /robot/state must publish at least 1 msg..."
if ! ros2 topic echo /robot/state --once >/dev/null 2>&1; then
  echo "[FATAL] /robot/state not available. Start sim_backend first." >&2
  exit 1
fi
echo "[PASS] /robot/state OK"

echo "[CHECK] /robot/execute_skill action server must exist..."
if ! ros2 action list -t | grep -q "/robot/execute_skill"; then
  echo "[FATAL] /robot/execute_skill not found. Start skill_server first." >&2
  exit 1
fi
if ! ros2 action list -t | grep -q "hand_skill_interfaces/action/ExecuteSkill"; then
  echo "[FATAL] /robot/execute_skill type mismatch. Expected hand_skill_interfaces/action/ExecuteSkill" >&2
  ros2 action list -t | grep "/robot/execute_skill" || true
  exit 1
fi
echo "[PASS] action server OK"

echo "[PASS] Gate 3-proc satisfied (sim_backend + skill_server ready)."
