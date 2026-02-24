#!/usr/bin/env bash
set -e
set -o pipefail
RUN_ID="${RUN_ID:-$(date -u +%Y%m%d_%H%M%S)}"

source /root/ros2_ws_real/tools/day05/common_env.sh
sanitize_env
cd /root/ros2_ws_real

# disk-level evidence paths
EXEC="/root/ros2_ws_real/install/robot_orchestrator_v03/lib/robot_orchestrator_v03/regression_v03"
if [[ ! -x "$EXEC" ]]; then
  echo "[FATAL] missing executable: $EXEC"
  exit 2
fi

POLICY="${1:-rule}"  # rule|model
CFG="/root/ros2_ws_real/tools/day05/config_v03.yaml"

mkdir -p "/root/ros2_ws_real/artifacts/day05/${RUN_ID}" "/root/ros2_ws_real/metrics/day05/${RUN_ID}"

# save environment snapshot as evidence
env | sort > "/root/ros2_ws_real/artifacts/day05/${RUN_ID}/env.txt"

"$EXEC" --config "$CFG" --run-id "$RUN_ID" --policy "$POLICY" \
  | tee "/root/ros2_ws_real/artifacts/day05/${RUN_ID}/regression_stdout.txt"

echo "[OK] metrics => /root/ros2_ws_real/metrics/day05/${RUN_ID}/metrics_report_v03.json"
