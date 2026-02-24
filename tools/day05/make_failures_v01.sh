#!/usr/bin/env bash
set -e
set -o pipefail

BASE="/root/ros2_ws_real/failures/cases_v0.1"
DAY="day05"
TS="$(date -u +%Y%m%d_%H%M%S)"

mk_case () {
  local case_id="$1"
  local tag="$2"
  local desc="$3"
  mkdir -p "${BASE}/${case_id}/evidence" "${BASE}/${case_id}"
  cat > "${BASE}/${case_id}/README.md" <<EOT
# ${case_id}
- tag: ${tag}
- description: ${desc}

## Expected
- See repro.sh

## Actual
- See evidence/*

## Root cause
- (Fill after you confirm)

## Fix
- (Fill after you confirm)

## Regression evidence
- fail: evidence/fail_metrics_report.json
- pass: evidence/pass_metrics_report.json
EOT
}

# Case 1: invalid skill -> action error (mapping/skill)
CID="case_${TS}_01_invalid_skill"
mk_case "$CID" "mapping/skill" "Set skill_name invalid => expect goal rejected or action error_code != 0"
cat > "${BASE}/${CID}/repro.sh" <<'EOT'
#!/usr/bin/env bash
set -e
set -o pipefail
cd /root/ros2_ws_real
# fail run: set skill_name to invalid (no file edit; temporary override via env+sed copy)
TMP="/tmp/config_fail_invalid_skill.yaml"
cp tools/day05/config_v03.yaml "$TMP"
sed -i 's/^skill_name:.*$/skill_name: "__INVALID__"/' "$TMP"
RUN_ID="fail_invalid_skill_$(date -u +%Y%m%d_%H%M%S)"
source tools/day05/common_env.sh; sanitize_env
EXEC="install/robot_orchestrator_v03/lib/robot_orchestrator_v03/regression_v03"
"$EXEC" --config "$TMP" --run-id "$RUN_ID" --policy rule || true
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "failures/cases_v0.1/'"$CID"'/evidence/fail_metrics_report.json"

# pass run: restore AUTO skill_name (or your real skill)
RUN_ID="pass_invalid_skill_$(date -u +%Y%m%d_%H%M%S)"
"$EXEC" --config tools/day05/config_v03.yaml --run-id "$RUN_ID" --policy rule
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "failures/cases_v0.1/'"$CID"'/evidence/pass_metrics_report.json"
EOT
chmod +x "${BASE}/${CID}/repro.sh"

# Case 2: too tight timeout -> timeout (timing/timeout)
CID="case_${TS}_02_timeout"
mk_case "$CID" "timing/timeout" "Set goal_timeout_s tiny => expect timeout count > 0"
cat > "${BASE}/${CID}/repro.sh" <<'EOT'
#!/usr/bin/env bash
set -e
set -o pipefail
cd /root/ros2_ws_real
TMP="/tmp/config_fail_timeout.yaml"
cp tools/day05/config_v03.yaml "$TMP"
sed -i 's/goal_timeout_s:.*$/goal_timeout_s: 0.01/' "$TMP"
RUN_ID="fail_timeout_$(date -u +%Y%m%d_%H%M%S)"
source tools/day05/common_env.sh; sanitize_env
EXEC="install/robot_orchestrator_v03/lib/robot_orchestrator_v03/regression_v03"
"$EXEC" --config "$TMP" --run-id "$RUN_ID" --policy rule || true
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "failures/cases_v0.1/'"$CID"'/evidence/fail_metrics_report.json"

RUN_ID="pass_timeout_$(date -u +%Y%m%d_%H%M%S)"
"$EXEC" --config tools/day05/config_v03.yaml --run-id "$RUN_ID" --policy rule
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "failures/cases_v0.1/'"$CID"'/evidence/pass_metrics_report.json"
EOT
chmod +x "${BASE}/${CID}/repro.sh"

# Case 3: cancel -> canceled (cancel/semantics)
CID="case_${TS}_03_cancel"
mk_case "$CID" "cancel/semantics" "Set cancel_after_s > 0 => expect status=CANCELED or cancels count > 0"
cat > "${BASE}/${CID}/repro.sh" <<'EOT'
#!/usr/bin/env bash
set -e
set -o pipefail
cd /root/ros2_ws_real
TMP="/tmp/config_fail_cancel.yaml"
cp tools/day05/config_v03.yaml "$TMP"
# inject cancel_after_s to 0.1s
sed -i 's/cancel_after_s:.*$/cancel_after_s: 0.1/' "$TMP"
RUN_ID="fail_cancel_$(date -u +%Y%m%d_%H%M%S)"
source tools/day05/common_env.sh; sanitize_env
EXEC="install/robot_orchestrator_v03/lib/robot_orchestrator_v03/regression_v03"
"$EXEC" --config "$TMP" --run-id "$RUN_ID" --policy rule || true
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "failures/cases_v0.1/'"$CID"'/evidence/fail_metrics_report.json"

RUN_ID="pass_cancel_$(date -u +%Y%m%d_%H%M%S)"
"$EXEC" --config tools/day05/config_v03.yaml --run-id "$RUN_ID" --policy rule
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "failures/cases_v0.1/'"$CID"'/evidence/pass_metrics_report.json"
EOT
chmod +x "${BASE}/${CID}/repro.sh"

# Case 4: gate fail (metrics/threshold) - reproducible even if system OK
CID="case_${TS}_04_gate_fail"
mk_case "$CID" "metrics/gate" "Set state_hz_min absurdly high => expect pass=false (tests pipeline gate)"
cat > "${BASE}/${CID}/repro.sh" <<'EOT'
#!/usr/bin/env bash
set -e
set -o pipefail
cd /root/ros2_ws_real
TMP="/tmp/config_fail_gate.yaml"
cp tools/day05/config_v03.yaml "$TMP"
sed -i 's/state_hz_min:.*$/state_hz_min: 100000.0/' "$TMP"
RUN_ID="fail_gate_$(date -u +%Y%m%d_%H%M%S)"
source tools/day05/common_env.sh; sanitize_env
EXEC="install/robot_orchestrator_v03/lib/robot_orchestrator_v03/regression_v03"
"$EXEC" --config "$TMP" --run-id "$RUN_ID" --policy rule || true
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "failures/cases_v0.1/'"$CID"'/evidence/fail_metrics_report.json"

RUN_ID="pass_gate_$(date -u +%Y%m%d_%H%M%S)"
"$EXEC" --config tools/day05/config_v03.yaml --run-id "$RUN_ID" --policy rule
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "failures/cases_v0.1/'"$CID"'/evidence/pass_metrics_report.json"
EOT
chmod +x "${BASE}/${CID}/repro.sh"

# Case 5: model placeholder (policy/model) - ensures clear failure semantics
CID="case_${TS}_05_model_placeholder"
mk_case "$CID" "policy/model" "Run with --policy model => should fail with NotImplementedError (expected today)"
cat > "${BASE}/${CID}/repro.sh" <<'EOT'
#!/usr/bin/env bash
set -e
set -o pipefail
cd /root/ros2_ws_real
RUN_ID="fail_model_placeholder_$(date -u +%Y%m%d_%H%M%S)"
source tools/day05/common_env.sh; sanitize_env
EXEC="install/robot_orchestrator_v03/lib/robot_orchestrator_v03/regression_v03"
"$EXEC" --config tools/day05/config_v03.yaml --run-id "$RUN_ID" --policy model || true
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "failures/cases_v0.1/'"$CID"'/evidence/fail_metrics_report.json"

RUN_ID="pass_model_placeholder_rule_$(date -u +%Y%m%d_%H%M%S)"
"$EXEC" --config tools/day05/config_v03.yaml --run-id "$RUN_ID" --policy rule
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "failures/cases_v0.1/'"$CID"'/evidence/pass_metrics_report.json"
EOT
chmod +x "${BASE}/${CID}/repro.sh"

echo "[OK] failures v0.1 skeleton created under ${BASE}"
echo "Next: run each repro.sh (requires bringup running)."
