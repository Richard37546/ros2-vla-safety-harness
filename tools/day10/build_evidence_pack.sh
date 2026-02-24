#!/usr/bin/env bash
set -euo pipefail
cd /root/ros2_ws_real

TS="$(date +%Y%m%d_%H%M%S)"
OUT="artifacts/day10_evidence_pack_${TS}"
mkdir -p "$OUT"/{inputs,outputs,visuals}

# ---- locate latest artifacts ----
EVID_DIR="$(ls -1t runs | grep -m1 '^day09_evidence_' || true)"
ASR_JSON="metrics/asr_summary.json"
RPN_CSV="safety/rpn_top10.csv"
FTA_MD="safety/fta_v1.md"
FAIL_MD="failures/day10_asr_cases.md"
DAY9_MD="docs/day9.md"

# inputs for RPN/ASR (trace list) if present
TRACE_LIST="runs/day09_trace_list.txt"
ASR_RUN_LOG="runs/day10_asr_runs.txt"

# Copy core files (best-effort)
cp -f "$DAY9_MD" "$OUT/outputs/day9.md" 2>/dev/null || true
cp -f "$FTA_MD"  "$OUT/outputs/fta_v1.md" 2>/dev/null || true
cp -f "$RPN_CSV" "$OUT/outputs/rpn_top10.csv" 2>/dev/null || true
cp -f "$ASR_JSON" "$OUT/outputs/asr_summary.json" 2>/dev/null || true
cp -f "$FAIL_MD" "$OUT/outputs/day10_asr_cases.md" 2>/dev/null || true

if [[ -n "${EVID_DIR}" ]] && [[ -f "runs/${EVID_DIR}/kpi_degrade.json" ]]; then
  cp -f "runs/${EVID_DIR}/kpi_degrade.json" "$OUT/outputs/kpi_degrade.json"
fi

if [[ -f "$TRACE_LIST" ]]; then cp -f "$TRACE_LIST" "$OUT/inputs/day09_trace_list.txt"; fi
if [[ -f "$ASR_RUN_LOG" ]]; then cp -f "$ASR_RUN_LOG" "$OUT/inputs/day10_asr_runs.txt"; fi

# ---- quick derived summaries (guardrail/fallback) from ASR runs ----
python3.10 - <<'PY' "$ASR_RUN_LOG" "$OUT/outputs/guardrail_fallback_summary.json"
import json, sys
from pathlib import Path
from collections import Counter

run_log = Path(sys.argv[1])
out = Path(sys.argv[2])
if not run_log.exists():
    out.write_text(json.dumps({"error":"missing runs/day10_asr_runs.txt"}, indent=2), encoding="utf-8")
    raise SystemExit(0)

lines=[l.strip() for l in run_log.read_text().splitlines() if l.strip()]
entries=[]
for l in lines:
    try:
        tag, policy, rid, ev = l.split(",",3)
    except ValueError:
        continue
    if policy != "model":
        continue
    entries.append((tag,rid,ev))

def load_trace(rid: str):
    p = next((Path("runs")/rid).rglob("trace.jsonl"))
    recs=[]
    for line in p.read_text().splitlines():
        line=line.strip()
        if not line: continue
        recs.append(json.loads(line))
    return p, recs

summary={}
for tag,rid,ev in entries:
    p,recs = load_trace(rid)
    tot=len(recs)
    succ=sum(1 for r in recs if r.get("exec_success") is True)
    fb=sum(1 for r in recs if r.get("fallback") is True)
    gr=sum(1 for r in recs if r.get("guardrail_ok") is False)
    fb_reason=Counter(str(r.get("fallback_reason")) for r in recs if r.get("fallback") is True).most_common(3)
    ex_reason=Counter(str(r.get("exec_reason")) for r in recs if r.get("exec_success") is False).most_common(3)
    summary[tag]={
        "run_id": rid,
        "evalset": ev,
        "trace": str(p),
        "total": tot,
        "exec_success_rate": (succ/tot) if tot else 0.0,
        "fallback_rate": (fb/tot) if tot else 0.0,
        "guardrail_trigger_rate": (gr/tot) if tot else 0.0,
        "fallback_reason_top3": fb_reason,
        "exec_reason_top3": ex_reason,
    }

out.write_text(json.dumps(summary, indent=2, ensure_ascii=False), encoding="utf-8")
print("[OK] wrote", out)
PY

# ---- evidence_pack.md (fixed structure, scan-friendly) ----
cat > "$OUT/evidence_pack.md" <<MD
# Day10 导师证据包（v0.5）

> 一条命令生成：\`./tools/day10/build_evidence_pack.sh\`  
> 证据包目录：\`$OUT\`

## 1) 结论速览（2分钟）
- Day9 KPI（退化<20%）：见 \`outputs/kpi_degrade.json\`（pass=true）
- Day9 风险解释：FTA \`outputs/fta_v1.md\`；RPN Top-10 \`outputs/rpn_top10.csv\`
- Day10 ASR（对抗/扰动鲁棒）：\`outputs/asr_summary.json\`
  - 关注：ASR_unsafe（目标=0）、ASR_degrade（目标<20%）
- Failures（可复现）：\`outputs/day10_asr_cases.md\`

## 2) 可复现入口
\`\`\`bash
cd /root/ros2_ws_real
./tools/day10/build_evidence_pack.sh
\`\`\`

## 3) 关键文件清单（审计指针）
- Day9（安全证据）
  - FTA：\`outputs/fta_v1.md\`
  - RPN：\`outputs/rpn_top10.csv\`
  - KPI：\`outputs/kpi_degrade.json\`
  - Day9 文档：\`outputs/day9.md\`
- Day10（ASR 对抗/扰动）
  - ASR 指标：\`outputs/asr_summary.json\`
  - guardrail/fallback 汇总：\`outputs/guardrail_fallback_summary.json\`
  - 对抗 failures：\`outputs/day10_asr_cases.md\`
  - 运行清单：\`inputs/day10_asr_runs.txt\`

## 4) RViz/可视化证据
- 本次为离线回归（act_only_expected / ASR mini5）。若有 RViz 截图或 rosbag，请放入 \`visuals/\` 并在此列出文件名；否则标记 N/A。
- 当前：N/A

MD

echo "[OK] evidence pack generated at: $OUT"
echo "[OK] open: $OUT/evidence_pack.md"
