#!/usr/bin/env bash
set -e  # 不用 -u，避免 source 时 unbound variable 把你踢下线

WS=/root/ros2_ws_real
RUN_ID="$(date +%Y%m%d_%H%M%S)"

ART="$WS/artifacts/day04/$RUN_ID"
MET="$WS/metrics/day04/$RUN_ID"
FAIL="$WS/failures"
LOG="$ART/logs"

mkdir -p "$ART" "$MET" "$FAIL" "$LOG"

echo "==[0] run_id =="
echo "$RUN_ID"

echo "==[1] anti-conda / clean env (HARD) =="
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
unset PYTHONPATH CONDA_PREFIX CONDA_DEFAULT_ENV CONDA_SHLVL
unset AMENT_PREFIX_PATH CMAKE_PREFIX_PATH COLCON_PREFIX_PATH ROS_PACKAGE_PATH
export ROS2CLI_NO_DAEMON=1
export COLCON_PYTHON_EXECUTABLE=/usr/bin/python3
export AMENT_PYTHON_EXECUTABLE=/usr/bin/python3

echo "==[2] ensure python deps (only if missing) =="
/usr/bin/python3 - <<'PY' || (apt-get update -y >/dev/null && apt-get install -y python3-empy python3-catkin-pkg python3-yaml >/dev/null)
import em, catkin_pkg, yaml
print("[OK] python deps present:", em.__file__)
PY

echo "==[3] source ROS underlay + overlay(best effort) =="
source /opt/ros/humble/setup.bash
if [ -f "$WS/install/setup.bash" ]; then
  source "$WS/install/setup.bash" || true
fi

# 关键：把 per-package prefix 放到 AMENT_PREFIX_PATH 前面，提升发现稳定性
export AMENT_PREFIX_PATH="$WS/install/hand_skill_server:$WS/install/hand_skill_interfaces:$WS/install/hand_orchestrator:$WS/install:${AMENT_PREFIX_PATH:-}"

echo "==[4] env evidence =="
{
  echo "RUN_ID=$RUN_ID"
  echo "DATE=$(date -Is)"
  echo "UNAME=$(uname -a)"
  echo "WHICH_PY=$(/usr/bin/which python3)"
  /usr/bin/python3 -V
  echo "AMENT_PREFIX_PATH=$AMENT_PREFIX_PATH"
} | tee "$MET/env.txt" >/dev/null

echo "==[5] sanity check binaries; build if missing =="
SKILL_BIN="$WS/install/hand_skill_server/lib/hand_skill_server/skill_server"
ORCH_BIN="$WS/install/hand_orchestrator/lib/hand_orchestrator/orchestrator_demo"

need_build=0
[ -x "$SKILL_BIN" ] || need_build=1
[ -x "$ORCH_BIN" ] || need_build=1

if [ "$need_build" = "1" ]; then
  echo "[WARN] binaries missing -> build selected pkgs"
  cd "$WS"
  rm -rf build/hand_skill_interfaces build/hand_skill_server build/hand_orchestrator \
         install/hand_skill_interfaces install/hand_skill_server install/hand_orchestrator \
         log/latest_build/hand_skill_interfaces log/latest_build/hand_skill_server log/latest_build/hand_orchestrator || true

  colcon build --packages-select hand_skill_interfaces hand_skill_server hand_orchestrator \
    --event-handlers console_direct+ \
    --cmake-args -DPython3_EXECUTABLE=/usr/bin/python3

  # 重新 source overlay
  source "$WS/install/setup.bash" || true
  export AMENT_PREFIX_PATH="$WS/install/hand_skill_server:$WS/install/hand_skill_interfaces:$WS/install/hand_orchestrator:$WS/install:${AMENT_PREFIX_PATH:-}"
fi

echo "==[6] start skill_server (absolute exec; log to artifacts) =="
SKILL_BIN="$WS/install/hand_skill_server/lib/hand_skill_server/skill_server"
SKILL_LOG="$LOG/skill_server.log"

# 尽量温和：只杀同一路径的进程，避免误伤
pkill -f "$SKILL_BIN" >/dev/null 2>&1 || true

nohup "$SKILL_BIN" --ros-args --params-file "$WS/src/hand_skill_server/config/limits.yaml" \
  >"$SKILL_LOG" 2>&1 &
SKILL_PID=$!
echo "[OK] skill_server pid=$SKILL_PID log=$SKILL_LOG"
sleep 1

echo "==[7] wait action server (/robot/execute_skill) up to 3s =="
/usr/bin/python3 - <<'PY'
import time
import rclpy
from rclpy.action import ActionClient
from hand_skill_interfaces.action import ExecuteSkill

rclpy.init()
node = rclpy.create_node("day4_wait_action")
cli = ActionClient(node, ExecuteSkill, "/robot/execute_skill")
ok = cli.wait_for_server(timeout_sec=3.0)
print("[ACTION_UP]" if ok else "[ACTION_NOT_READY]")
node.destroy_node()
rclpy.shutdown()
PY

echo "==[8] run orchestrator_demo (absolute exec) -> step6_metrics_report.json =="
ORCH_BIN="$WS/install/hand_orchestrator/lib/hand_orchestrator/orchestrator_demo"
ORCH_LOG="$LOG/orchestrator.log"

export RUN_ID="$RUN_ID"

# 用 timeout 防止卡死（20s 够用；你要更大可以改）
timeout 20s "$ORCH_BIN" >"$ORCH_LOG" 2>&1 || true
echo "[OK] orchestrator log: $ORCH_LOG"

echo "==[9] verify step6 report exists (hard) =="
STEP6="$MET/step6_metrics_report.json"
if [ ! -f "$STEP6" ]; then
  echo "[FAIL] missing: $STEP6"
  echo "Try locate latest under metrics/day04:"
  find "$WS/metrics/day04" -maxdepth 2 -name step6_metrics_report.json -printf "%T@ %p\n" 2>/dev/null | sort -nr | head -n 5 || true
  echo "Last 80 lines of orchestrator log:"
  tail -n 80 "$ORCH_LOG" || true
  echo "Last 80 lines of skill_server log:"
  tail -n 80 "$SKILL_LOG" || true
  exit 2
fi
echo "[PASS] step6 report: $STEP6"

echo "==[10] merge -> metrics_report.json (unified schema) =="
export RUN_ID="$RUN_ID"
/usr/bin/python3 "$WS/tools/day04/merge_metrics.py"

FINAL="$MET/metrics_report.json"
echo "[PASS] final metrics: $FINAL"

echo "==[11] auto failure archive (if all calls failed) =="
/usr/bin/python3 - <<PY
import json, os, time
from pathlib import Path

WS=Path("/root/ros2_ws_real")
RUN_ID=os.environ.get("RUN_ID","").strip().strip("\"'") or time.strftime("%Y%m%d_%H%M%S")
MET=WS/"metrics"/"day04"/RUN_ID
FAIL=WS/"failures"

step6 = json.loads((MET/"step6_metrics_report.json").read_text(encoding="utf-8"))
calls = step6.get("calls",[])
any_ok = any(c.get("ok") for c in calls) if calls else False

if any_ok:
    print("[INFO] at least one call OK -> no auto-failure case created")
    raise SystemExit(0)

d = FAIL / f"day04_auto_failure_{RUN_ID}"
d.mkdir(parents=True, exist_ok=True)
readme = d/"README.md"
readme.write_text(f"""# Failure Case (Auto Archived) {RUN_ID}

## Repro
1) Run: tools/day04/run_regression_v02.sh
2) Observe: metrics/day04/{RUN_ID}/metrics_report.json

## Expected
- At least one skill call OK.

## Actual
- All calls failed.

## Evidence
- step6: metrics/day04/{RUN_ID}/step6_metrics_report.json
- final: metrics/day04/{RUN_ID}/metrics_report.json
- logs:
  - artifacts/day04/{RUN_ID}/logs/skill_server.log
  - artifacts/day04/{RUN_ID}/logs/orchestrator.log

## Suspected Root Cause
- server not ready / timeout too small / action rejected / safety reject.

## Fix
- (fill after debug)

## Regression
- rerun tools/day04/run_regression_v02.sh after fix and link new RUN_ID
""", encoding="utf-8")
print(f"[DONE] wrote failure case: {readme}")
PY

echo "==[12] graceful stop server we started =="
# 尽量优雅 SIGINT；不强依赖 PID 存在
kill -INT "${SKILL_PID}" >/dev/null 2>&1 || true
sleep 0.5
kill -TERM "${SKILL_PID}" >/dev/null 2>&1 || true

echo ""
echo "=== DAY4 RUN DONE ==="
echo "run_id: $RUN_ID"
echo "metrics: $MET/metrics_report.json"
echo "step6:   $MET/step6_metrics_report.json"
echo "logs:    $LOG/"
echo "failures (if any): $WS/failures/day04_auto_failure_$RUN_ID"
