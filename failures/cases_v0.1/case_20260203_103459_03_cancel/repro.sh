#!/usr/bin/env bash
set -e
set -o pipefail
cd /root/ros2_ws_real
CASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
mkdir -p "$CASE_DIR/evidence"
TMP="/tmp/config_fail_cancel.yaml"
cp tools/day05/config_v03.yaml "$TMP"
# inject cancel_after_s to 0.1s
sed -i 's/cancel_after_s:.*$/cancel_after_s: 0.1/' "$TMP"
RUN_ID="fail_cancel_$(date -u +%Y%m%d_%H%M%S)"
source tools/day05/common_env.sh; sanitize_env
EXEC="install/robot_orchestrator_v03/lib/robot_orchestrator_v03/regression_v03"
"$EXEC" --config "$TMP" --run-id "$RUN_ID" --policy rule || true
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "$CASE_DIR/evidence/fail_metrics_report.json"

RUN_ID="pass_cancel_$(date -u +%Y%m%d_%H%M%S)"
"$EXEC" --config tools/day05/config_v03.yaml --run-id "$RUN_ID" --policy rule || true || true
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "$CASE_DIR/evidence/pass_metrics_report.json"
