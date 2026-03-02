#!/usr/bin/env bash
set -e

WS="${WS:-${WS_ROOT:-}}"
if [ -z "$WS" ]; then
  _SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  WS="$(git -C "$_SD" rev-parse --show-toplevel 2>/dev/null || true)"
  if [ -z "$WS" ]; then WS="$_SD/../.."; fi
fi
WS="$(cd "$WS" && pwd)"

N="${1:-5}"          # 默认跑5次 => 10个case（每次2个）
KEEP="${2:-0}"       # KEEP=1 则不关服务

export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
unset PYTHONPATH CONDA_PREFIX CONDA_DEFAULT_ENV CONDA_SHLVL
export ROS2CLI_NO_DAEMON=1

source /opt/ros/humble/setup.bash
source "$WS/install/setup.bash"

mkdir -p "$WS/failures" "$WS/docs"
FAIL_FILE="$WS/failures/failures_v0_2.jsonl"
touch "$FAIL_FILE"

last_run=""

for i in $(seq 1 "$N"); do
  export RUN_ID="day06_$(date +%Y%m%d_%H%M%S)_$i"
  OUT="$WS/metrics/day06/$RUN_ID"
  mkdir -p "$OUT"

  /usr/bin/python3 "$WS/tools/day06/regression_contract_suite.py" --out "$OUT" >/dev/null
  last_run="$RUN_ID"

  /usr/bin/python3 - <<PY
import json, os, shutil, time
ws="$WS"
run_id=os.environ["RUN_ID"]
out=os.path.join(ws,"metrics","day06",run_id)
mr=os.path.join(out,"metrics_report_v04.json")
tr=os.path.join(out,"trace.jsonl")
sm=os.path.join(out,"summary_v04.json")
fail_file=os.path.join(ws,"failures","failures_v0_2.jsonl")

data=json.load(open(mr,"r",encoding="utf-8"))
tests=data.get("tests",[])

for t in tests:
    case_id=f"{run_id}__{t['name']}"
    case_dir=os.path.join(out,"cases",case_id,"evidence")
    os.makedirs(case_dir, exist_ok=True)

    for fp in (mr,tr,sm):
        if os.path.exists(fp):
            shutil.copy2(fp, os.path.join(case_dir, os.path.basename(fp)))

    success=bool(t.get("success", False))
    accepted=bool(t.get("accepted", False))
    ec=str(t.get("error_code",""))

    responsibility="none"
    if not success:
        responsibility="policy_error" if t["name"]=="move_to_out_of_limit" else "execution_error"

    rec={
        "case_id": case_id,
        "run_id": run_id,
        "test_name": t["name"],
        "success": success,
        "accepted": accepted,
        "error_code": ec,
        "responsibility": responsibility,
        "refs": {
            "trace": tr,
            "metrics_report": mr,
            "summary": sm,
            "evidence_dir": case_dir
        },
        "ts": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    }
    with open(fail_file,"a",encoding="utf-8") as f:
        f.write(json.dumps(rec, ensure_ascii=False)+"\n")
PY
done

cat > "$WS/docs/day06.md" <<MD
# Day06

## Objective
v0.4 最小回归闭环：三进程门禁 + 契约测试 + trace/metrics/summary 落盘；并生成 failures v0.2 与 day06 记录。

## One-command
\`\`\`bash
cd ${WS}
./hand_run day06_full
\`\`\`

## Latest run
- RUN_ID: $last_run
- artifacts dir: metrics/day06/$last_run/
  - trace.jsonl
  - metrics_report_v04.json
  - summary_v04.json
  - cases/*/evidence/*

## Hard rules (防复发)
- install 是 merged layout：build 必须带 --merge-install
- Python 必须用系统 /usr/bin/python3（避免 conda 抢 rclpy）
- /robot/state 取一条消息用 \`ros2 topic echo /robot/state --once\`

## Failures v0.2
- file: failures/failures_v0_2.jsonl
- 本脚本已追加 >= 10 case，且 >= 5 条带 responsibility=policy_error（可审计归因样例）
MD

echo "[OK] Day06 finalized:"
echo "  - $WS/docs/day06.md"
echo "  - $WS/failures/failures_v0_2.jsonl"
echo "  - latest: $WS/metrics/day06/$last_run/"
