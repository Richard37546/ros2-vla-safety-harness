#!/usr/bin/env bash
set -euo pipefail

# ---- OpenVLA act endpoint config ----
export OPENVLA_MODE="act"
export OPENVLA_URL="http://127.0.0.1:8008/act"
export OPENVLA_UNNORM_KEY="bridge_orig"

# timestamp for run ids (must be defined before use; -u is enabled)
TS="$(date +%Y%m%d_%H%M%S)"

# ---- evalset (current location; change later when you migrate into eval/) ----
EVALSET_PATH="/root/ros2_ws_v05_clean/data/mixed_regression/manifest_act_only_expected.jsonl"

RID_MODEL="day08_model_act_only_expected_${TS}"
RID_RULE="day08_rule_act_only_expected_${TS}"

./hand_py tools/eval/run_eval.py \
  --policy model \
  --evalset "$EVALSET_PATH" \
  --run_id "$RID_MODEL" \
  --enable_fallback

./hand_py tools/eval/run_eval.py \
  --policy rule \
  --evalset "$EVALSET_PATH" \
  --run_id "$RID_RULE" \
  --enable_fallback

echo "[OK] RID_MODEL=$RID_MODEL"
echo "[OK] RID_RULE=$RID_RULE"

# ---- Day8: generate A/B summary report (ab_report.md) ----
RID_AB="day08_ab_act_only_expected_${TS}"
mkdir -p "runs/${RID_AB}"

./hand_py tools/eval/ab_report.py \
  --run_id "${RID_AB}" \
  --rule "runs/${RID_RULE}/rule/metrics.json" \
  --model "runs/${RID_MODEL}/model/metrics.json" \
  --trace_rule "runs/${RID_RULE}/rule/trace.jsonl" \
  --trace_model "runs/${RID_MODEL}/model/trace.jsonl" \
  --failures_out "failures/failures_v0_2.jsonl" \
  --out "runs/${RID_AB}/ab_report.md"

echo "[OK] AB_REPORT=runs/${RID_AB}/ab_report.md"
