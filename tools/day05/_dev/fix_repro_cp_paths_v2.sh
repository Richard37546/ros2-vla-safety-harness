#!/usr/bin/env bash
set -e
set -o pipefail
WS="/root/ros2_ws_real"
shopt -s nullglob

for f in "$WS"/failures/cases_v0.1/case_*/repro.sh; do
  python3 - "$f" <<'PY'
import sys, re
from pathlib import Path

p = Path(sys.argv[1])
s = p.read_text(encoding="utf-8")

case_dir_line = 'CASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"'
evidence_line  = 'mkdir -p "$CASE_DIR/evidence"'

# 1) 确保在 workspace
if "cd /root/ros2_ws_real" not in s:
    s = s.replace("#!/usr/bin/env bash\n", "#!/usr/bin/env bash\ncd /root/ros2_ws_real\n", 1)

# 2) 修正/插入 CASE_DIR + evidence mkdir（覆盖任何坏写法）
s = re.sub(r'^CASE_DIR=.*$', case_dir_line, s, flags=re.M)
s = re.sub(r'^mkdir -p .*evidence.*$', evidence_line, s, flags=re.M)

if "CASE_DIR=" not in s:
    s = s.replace("cd /root/ros2_ws_real\n",
                  "cd /root/ros2_ws_real\n"+case_dir_line+"\n"+evidence_line+"\n", 1)
else:
    if evidence_line not in s:
        s = re.sub(r'^(CASE_DIR=.*)$', r'\1\n'+evidence_line, s, flags=re.M)

# 3) 修正 cp 目标路径（全部改为 $CASE_DIR/evidence）
s = re.sub(r'cp\s+"metrics/day05/\$\{RUN_ID\}/metrics_report_v03\.json"\s+".*?/evidence/fail_metrics_report\.json"',
           'cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "$CASE_DIR/evidence/fail_metrics_report.json"', s)
s = re.sub(r'cp\s+"metrics/day05/\$\{RUN_ID\}/metrics_report_v03\.json"\s+".*?/evidence/pass_metrics_report\.json"',
           'cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "$CASE_DIR/evidence/pass_metrics_report.json"', s)

p.write_text(s, encoding="utf-8")
print("[OK] patched", p)
PY
  chmod +x "$f"
done

echo "[OK] all repro.sh fixed (CASE_DIR + evidence + cp paths)"
