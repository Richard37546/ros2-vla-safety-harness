#!/usr/bin/env bash
set -euo pipefail

WS="$(pwd)"
REG="$WS/tools/day05/run_regression_v03.sh"

# 你通过的 orchestrator 命令（不默认 timeout）
export ORCH_CMD="ros2 run hand_orchestrator hand_orchestrator_node"
export ORCH_TIMEOUT_S="${ORCH_TIMEOUT_S:-0}"  # 0=disabled (recommended)

up()   { ./hand_run up  >/dev/null 2>&1 || ./hand_run up; }
down() { ./hand_run down >/dev/null 2>&1 || true; }

run_case() {
  local name="$1"
  local setup="$2"
  local teardown="$3"

  echo "=== [CASE] $name ==="
  down
  up

  # setup failure condition
  bash -lc "$setup" || true

  export RUN_ID="${name}_$(date -u +%Y%m%d_%H%M%S)"
  bash "$REG" rule || true

  echo "--- report ---"
  cat "metrics/day05/${RUN_ID}/metrics_report_v03.json" || true
  echo "--- stdout (last 30) ---"
  tail -n 30 "artifacts/day05/${RUN_ID}/logs/regression_stdout.txt" 2>/dev/null || true
  echo

  # teardown / restore
  bash -lc "$teardown" || true
}

echo "[RUN] failures quick suite"
echo

# F01: /hand/state missing (kill hand_sim_node)
run_case "f01_hand_state_missing" \
  'pkill -f hand_sim_node || true' \
  'true'

# F02: action server missing (kill skill_server => /robot/execute_skill gone)
run_case "f02_action_server_missing" \
  'pkill -f skill_server || true' \
  'true'

# F03: robot state missing (kill sim_backend => /robot/state gone)
run_case "f03_robot_state_missing" \
  'pkill -f sim_backend || true' \
  'true'

# F04: ORCH_CMD not set (script-level failure)
run_case "f04_orch_cmd_not_set" \
  'unset ORCH_CMD || true' \
  'export ORCH_CMD="ros2 run hand_orchestrator hand_orchestrator_node"'

# F05: invalid orchestrator command (non-zero rc)
run_case "f05_orch_cmd_invalid" \
  'export ORCH_CMD="ros2 run hand_orchestrator DOES_NOT_EXIST"' \
  'export ORCH_CMD="ros2 run hand_orchestrator hand_orchestrator_node"'

echo "[DONE] all cases finished."
echo "Hint: list reports => find metrics/day05 -name metrics_report_v03.json | sort"
