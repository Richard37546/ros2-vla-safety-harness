#!/usr/bin/env bash
set -e
set -o pipefail
cd /root/ros2_ws_real
CASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
mkdir -p "$CASE_DIR/evidence"
TMP="/tmp/config_fail_timeout.yaml"
cp tools/day05/config_v03.yaml "$TMP"
sed -i 's/goal_timeout_s:.*$/goal_timeout_s: 0.01/' "$TMP"
RUN_ID="fail_timeout_$(date -u +%Y%m%d_%H%M%S)"
source tools/day05/common_env.sh; sanitize_env
EXEC="install/robot_orchestrator_v03/lib/robot_orchestrator_v03/regression_v03"
"$EXEC" --config "$TMP" --run-id "$RUN_ID" --policy rule || true
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "$CASE_DIR/evidence/fail_metrics_report.json"

RUN_ID="pass_timeout_$(date -u +%Y%m%d_%H%M%S)"
"$EXEC" --config tools/day05/config_v03.yaml --run-id "$RUN_ID" --policy rule || true || true
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "$CASE_DIR/evidence/pass_metrics_report.json"
