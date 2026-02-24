#!/usr/bin/env bash
set -euo pipefail
export OPENVLA_URL="http://127.0.0.1:8008/act"
export OPENVLA_UNNORM_KEY="bridge_orig"

RID_MODEL="day08_model_act_only_expected_$(date +%Y%m%d_%H%M%S)"
RID_RULE="day08_rule_act_only_expected_$(date +%Y%m%d_%H%M%S)"

./hand_py tools/eval/run_eval.py --policy model --evalset data/mixed_regression/manifest_act_only_expected.jsonl --run_id "$RID_MODEL" --enable_fallback
./hand_py tools/eval/run_eval.py --policy rule  --evalset data/mixed_regression/manifest_act_only_expected.jsonl --run_id "$RID_RULE"  --enable_fallback

echo "[OK] RID_MODEL=$RID_MODEL"
echo "[OK] RID_RULE=$RID_RULE"
