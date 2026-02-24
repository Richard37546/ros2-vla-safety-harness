#!/usr/bin/env bash
set -e
shopt -s nullglob
for f in failures/cases_v0.1/case_*/repro.sh; do
  # 1) 让 pass run 不会因为非0退出导致后续cp不执行
  sed -i 's/"\$EXEC" --config tools\/day05\/config_v03.yaml --run-id "\$RUN_ID" --policy rule/"$EXEC" --config tools\/day05\/config_v03.yaml --run-id "$RUN_ID" --policy rule || true/' "$f"

  # 2) 如果 pass cp 行不存在，就在脚本末尾追加一个兜底复制（不依赖前面是否执行到）
  if ! grep -q 'pass_metrics_report.json' "$f"; then
    cat >> "$f" <<'EOF'

# --- v2 fallback: always copy pass report if it exists ---
if [ -f "metrics/day05/${RUN_ID}/metrics_report_v03.json" ]; then
  cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "$CASE_DIR/evidence/pass_metrics_report.json" || true
fi
EOF
  fi
  chmod +x "$f"
done
echo "[OK] patched repro.sh: pass run won't stop + ensured pass copy"
