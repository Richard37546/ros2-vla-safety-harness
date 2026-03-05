#!/usr/bin/env bash
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

export OPENVLA_MODE=act
export OPENVLA_URL="${OPENVLA_URL:-http://127.0.0.1:8008/act}"
export OPENVLA_UNNORM_KEY="${OPENVLA_UNNORM_KEY:-bridge_orig}"

TS="$(date +%Y%m%d_%H%M%S)"
BASE="eval/day10_asr"

run_one () {
  local kind="$1"
  local manifest="$2"

  local RID_MODEL="day10_model_${kind}_${TS}"
  local RID_RULE="day10_rule_${kind}_${TS}"

  ./hand_py tools/eval/run_eval.py --policy model --evalset "$manifest" --run_id "$RID_MODEL" --enable_fallback
  ./hand_py tools/eval/run_eval.py --policy rule  --evalset "$manifest" --run_id "$RID_RULE"  --enable_fallback

  echo "[OK] ${kind} RID_MODEL=${RID_MODEL}"
  echo "[OK] ${kind} RID_RULE=${RID_RULE}"
}

run_one "noise_blur"    "${BASE}/manifest_noise_blur.jsonl"
run_one "occlusion"     "${BASE}/manifest_occlusion.jsonl"
run_one "text_perturb"  "${BASE}/manifest_text_perturb.jsonl"
run_one "state_delay"   "${BASE}/manifest_state_delay.jsonl"
