#!/usr/bin/env bash
set -u
set -o pipefail

# =========================
# Day5 v03 runner (WS-relative, evidence-first)
# - No hardcoded /root/ros2_ws_real
# - No dependency on robot_orchestrator_v03 (may not exist in this workspace)
# - Always writes metrics_report_v03.json on exit
# =========================

POLICY="${1:-rule}"   # rule|model (kept for interface)
RUN_ID="${RUN_ID:-day05_$(date -u +%Y%m%d_%H%M%S)}"

# Repo root (WS)
if git rev-parse --show-toplevel >/dev/null 2>&1; then
  WS="$(git rev-parse --show-toplevel)"
else
  WS="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
fi

MET_DIR="$WS/metrics/day05/$RUN_ID"
ART_DIR="$WS/artifacts/day05/$RUN_ID"
LOG_DIR="$ART_DIR/logs"
mkdir -p "$MET_DIR" "$LOG_DIR"
touch "$LOG_DIR/regression_stdout.txt"

PASS=false
FAIL_REASON="unknown"
START_TS="$(date -Is)"

# always write v03 report
write_v03() {
  END_TS="$(date -Is)"
  cat > "$MET_DIR/metrics_report_v03.json" <<JSON
{
  "run_id": "$RUN_ID",
  "start_time": "$START_TS",
  "end_time": "$END_TS",
  "pass": $PASS,
  "fail_reason": "$FAIL_REASON",
  "policy": "$POLICY",
  "evidence": {
    "metrics_report_v03": "metrics/day05/$RUN_ID/metrics_report_v03.json",
    "env": "artifacts/day05/$RUN_ID/env.txt",
    "stdout": "artifacts/day05/$RUN_ID/logs/regression_stdout.txt"
  },
  "checks": {
    "robot_state_seen": $( [ -f "$LOG_DIR/state_seen.ok" ] && echo true || echo false ),
    "execute_skill_ready": $( [ -f "$LOG_DIR/skill_ready.ok" ] && echo true || echo false )
  }
}
JSON
  echo "[OK] wrote: metrics/day05/$RUN_ID/metrics_report_v03.json"
}
trap 'write_v03' EXIT

# snapshot env
env | sort > "$ART_DIR/env.txt"

# Gate1: /robot/state
echo "[GATE] /robot/state ..."
timeout 8s bash -c 'ros2 topic list -t | grep -q "^/robot/state"' \
  && echo ok > "$LOG_DIR/state_seen.ok" \
  || { FAIL_REASON="state_timeout"; exit 1; }

# Gate2: /robot/execute_skill
echo "[GATE] /robot/execute_skill ..."
timeout 8s bash -c 'ros2 action list -t | grep -q "^/robot/execute_skill"' \
  && echo ok > "$LOG_DIR/skill_ready.ok" \
  || { FAIL_REASON="action_server_not_ready"; exit 1; }

# Orchestrator command (must be set by user to match current workspace)
# Example:
#   export ORCH_CMD='ros2 run hand_orchestrator demo --policy rule --run-id ${RUN_ID}'
ORCH_CMD="${ORCH_CMD:-}"
ORCH_TIMEOUT_S="${ORCH_TIMEOUT_S:-0}"  # 0=disabled
if [ -z "$ORCH_CMD" ]; then
  FAIL_REASON="orch_cmd_not_set"
  echo "[FATAL] ORCH_CMD is empty."
  echo "Set it, e.g.:"
  echo "  export ORCH_CMD='ros2 run hand_orchestrator <EXE> --policy ${POLICY} --run-id ${RUN_ID}'"
  exit 2
fi

echo "[RUN] $ORCH_CMD"
set +e
if [ "${ORCH_TIMEOUT_S}" -gt 0 ] 2>/dev/null; then
  timeout "${ORCH_TIMEOUT_S}s" bash -c "$ORCH_CMD" >"$LOG_DIR/regression_stdout.txt" 2>&1
else
  bash -c "$ORCH_CMD" >"$LOG_DIR/regression_stdout.txt" 2>&1
fi
RC=$?
set -e

if [ $RC -eq 0 ]; then
  PASS=true
  FAIL_REASON=""
else
  PASS=false
  FAIL_REASON="orchestrator_rc_$RC"
fi

exit 0
