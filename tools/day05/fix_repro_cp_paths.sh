#!/usr/bin/env bash
set -e
WS="/root/ros2_ws_real"

for f in "$WS"/failures/cases_v0.1/case_*/repro.sh; do
  [ -f "$f" ] || continue

  python3 - <<PY
from pathlib import Path
import re

p = Path("$f")
s = p.read_text(encoding="utf-8")

# 1) ensure CASE_DIR + evidence mkdir exists (idempotent)
if "CASE_DIR=" not in s:
    s = s.replace(
        "cd /root/ros2_ws_real\n",
        "cd /root/ros2_ws_real\n"
        "CASE_DIR=\"$(cd \"$(dirname \"${BASH_SOURCE[0]}\")\" && pwd)\"\n"
        "mkdir -p \"$CASE_DIR/evidence\"\n"
    )

# 2) rewrite cp destinations (fail/pass) to use CASE_DIR
s = re.sub(
    r'cp\s+"metrics/day05/\$\{RUN_ID\}/metrics_report_v03\.json"\s+".*?/evidence/fail_metrics_report\.json"',
    'cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "$CASE_DIR/evidence/fail_metrics_report.json"',
    s
)
s = re.sub(
    r'cp\s+"metrics/day05/\$\{RUN_ID\}/metrics_report_v03\.json"\s+".*?/evidence/pass_metrics_report\.json"',
    'cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "$CASE_DIR/evidence/pass_metrics_report.json"',
    s
)

p.write_text(s, encoding="utf-8")
PY

  chmod +x "$f"
done

echo "[OK] patched all repro.sh: cp -> \$CASE_DIR/evidence/"
