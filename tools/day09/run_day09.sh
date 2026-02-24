#!/usr/bin/env bash
set -euo pipefail
cd /root/ros2_ws_real

RID_RULE="${1:-$(ls -1t runs | grep -m1 '^day08_rule_act_only_expected_')}"
RID_MODEL="${2:-$(ls -1t runs | grep -m1 '^day08_model_act_only_expected_')}"
RID_FAIL="${3:-$(ls -1t runs | grep -m1 '^day09_model_fail2_' || true)}"

TRACE_LIST="runs/day09_trace_list.txt"
mkdir -p runs safety

: > "$TRACE_LIST"
find "runs/$RID_RULE"  -maxdepth 4 -name trace.jsonl -print >> "$TRACE_LIST"
find "runs/$RID_MODEL" -maxdepth 4 -name trace.jsonl -print >> "$TRACE_LIST"

if [[ -n "${RID_FAIL}" ]]; then
  find "runs/$RID_FAIL" -maxdepth 4 -name trace.jsonl -print >> "$TRACE_LIST"
else
  echo "[WARN] No RID_FAIL found (day09_model_fail2_*). RPN will be empty (all OK)."
fi

echo "[INFO] RID_RULE=$RID_RULE"
echo "[INFO] RID_MODEL=$RID_MODEL"
echo "[INFO] RID_FAIL=${RID_FAIL:-<none>}"
echo "[INFO] TRACE_LIST=$TRACE_LIST"
cat "$TRACE_LIST"

python3.10 scripts/gen_rpn_top10.py --trace_list "$TRACE_LIST" --out_csv safety/rpn_top10.csv --topn 10
python3.10 scripts/gen_kpi_degrade.py --rid_rule "$RID_RULE" --rid_model "$RID_MODEL"
echo "[OK] outputs: safety/rpn_top10.csv + runs/day09_evidence_*/kpi_degrade.json + safety/fta_v1.md (manual)"
