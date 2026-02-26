#!/usr/bin/env bash
set -e  # 不用 -u，避免 source 时 unbound variable 把你踢下线

# Repo root (no hardcode)
WS="${WS:-$(cd "$(dirname "$0")/../.." && pwd)}"
RUN_ID="${RUN_ID:-$(date +%Y%m%d_%H%M%S)}"
export WS RUN_ID

ART="$WS/artifacts/day04/$RUN_ID"
MET="$WS/metrics/day04/$RUN_ID"
FAIL="$WS/failures"
LOG="$ART/logs"
mkdir -p "$ART" "$MET" "$FAIL" "$LOG"

echo "==[0] run_id =="
echo "$RUN_ID"

echo "==[1] anti-conda / clean env (HARD) =="
# Keep system PATH first; remove conda influence.
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
unset CONDA_PREFIX CONDA_DEFAULT_ENV CONDA_SHLVL || true
unset LD_LIBRARY_PATH || true
unset AMENT_PREFIX_PATH CMAKE_PREFIX_PATH COLCON_PREFIX_PATH ROS_PACKAGE_PATH || true
export ROS2CLI_NO_DAEMON=1
export COLCON_PYTHON_EXECUTABLE=/usr/bin/python3
export AMENT_PYTHON_EXECUTABLE=/usr/bin/python3

echo "==[2] ensure python deps (only if missing) =="
/usr/bin/python3 - <<'PY' || (apt-get update -y >/dev/null && apt-get install -y python3-empy python3-catkin-pkg python3-yaml >/dev/null)
import em, catkin_pkg, yaml
print("[OK] python deps present:", em.__file__)
PY

echo "==[3] source ROS underlay + overlay(best effort) =="
set +u
source /opt/ros/humble/setup.bash
if [ -f "$WS/install/setup.bash" ]; then
  source "$WS/install/setup.bash" || true
fi
set -u

# Make Python packages visible even if setup hooks are missing after clean/build.
# Prefer current workspace first.
export AMENT_PREFIX_PATH="$WS/install:${AMENT_PREFIX_PATH:-}"
export CMAKE_PREFIX_PATH="$WS/install:/opt/ros/humble:${CMAKE_PREFIX_PATH:-}"

echo "==[4] env evidence =="
{
  echo "RUN_ID=$RUN_ID"
  echo "DATE=$(date -Is)"
  echo "UNAME=$(uname -a)"
  echo "WHICH_PY=$(/usr/bin/which python3)"
  /usr/bin/python3 -V
  echo "WS=$WS"
  echo "AMENT_PREFIX_PATH=$AMENT_PREFIX_PATH"
  echo "CMAKE_PREFIX_PATH=$CMAKE_PREFIX_PATH"
  echo "PYTHONPATH=$PYTHONPATH"
} | tee "$MET/env.txt" >/dev/null

echo "==[5] sanity check binaries; build if missing =="
SKILL_BIN="$WS/install/lib/hand_skill_server/skill_server"

need_build=0
[ -x "$SKILL_BIN" ] || need_build=1

/usr/bin/python3 - <<'PY' || need_build=1
import importlib
importlib.import_module("hand_skill_interfaces")
importlib.import_module("hand_orchestrator")
print("[OK] python imports ok")
PY

if [ "$need_build" = "1" ]; then
  echo "[WARN] missing binaries/imports -> build selected pkgs"
  cd "$WS"
  mkdir -p "$WS/install"

  # Clean only related outputs (keep other packages untouched)
  rm -rf build/hand_skill_interfaces build/hand_skill_server build/hand_orchestrator          install/hand_skill_interfaces install/hand_skill_server install/hand_orchestrator || true

  # 1) Build interfaces + server (symlink ok)
  colcon build --symlink-install --merge-install --install-base "$WS/install"     --packages-select hand_skill_interfaces hand_skill_server     --event-handlers console_direct+     --cmake-args -DPython3_EXECUTABLE=/usr/bin/python3 -DPYTHON_EXECUTABLE=/usr/bin/python3

  # 2) Build orchestrator WITHOUT symlink-install to ensure metadata is discoverable
  colcon build --merge-install --install-base "$WS/install"     --packages-select hand_orchestrator     --event-handlers console_direct+     --cmake-args -DPython3_EXECUTABLE=/usr/bin/python3 -DPYTHON_EXECUTABLE=/usr/bin/python3

  # Re-source overlay and refresh paths
  set +u
  source /opt/ros/humble/setup.bash
  source "$WS/install/setup.bash" || true
  set -u
  export AMENT_PREFIX_PATH="$WS/install:${AMENT_PREFIX_PATH:-}"
  export CMAKE_PREFIX_PATH="$WS/install:/opt/ros/humble:${CMAKE_PREFIX_PATH:-}"
fi

echo "==[6] start skill_server (absolute exec; log to artifacts) =="
SKILL_BIN="$WS/install/lib/hand_skill_server/skill_server"
SKILL_LOG="$LOG/skill_server.log"

# Only kill the exact binary path to avoid collateral
pkill -f "$SKILL_BIN" >/dev/null 2>&1 || true

nohup "$SKILL_BIN" --ros-args --params-file "$WS/src/hand_skill_server/config/limits.yaml"   >"$SKILL_LOG" 2>&1 &
SKILL_PID=$!
echo "[OK] skill_server pid=$SKILL_PID log=$SKILL_LOG"
sleep 1

echo "==[7] wait action server (/robot/execute_skill) up to 5s =="
/usr/bin/python3 - <<'PY'
import rclpy
from rclpy.action import ActionClient
from hand_skill_interfaces.action import ExecuteSkill

rclpy.init()
node = rclpy.create_node("day4_wait_action")
cli = ActionClient(node, ExecuteSkill, "/robot/execute_skill")
ok = cli.wait_for_server(timeout_sec=5.0)
print("[ACTION_UP]" if ok else "[ACTION_NOT_READY]")
node.destroy_node()
rclpy.shutdown()
PY

echo "==[8] run orchestrator (python import, no console_scripts metadata dependency) =="
ORCH_LOG="$LOG/orchestrator.log"
: > "$ORCH_LOG"
timeout 20s env WS="$WS" RUN_ID="$RUN_ID" PYTHONPATH="$WS/install/local/lib/python3.10/dist-packages:$WS/install/lib/python3.10/site-packages:$WS/src/hand_orchestrator:${PYTHONPATH:-}" /usr/bin/python3 -c "from hand_orchestrator.demo import main; main()" >"$ORCH_LOG" 2>&1 || true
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
export WS="$WS"
/usr/bin/python3 "$WS/tools/day04/merge_metrics.py"

FINAL="$MET/metrics_report.json"
echo "[PASS] final metrics: $FINAL"

echo "==[11] auto failure archive (if all calls failed) =="
export WS="$WS"
/usr/bin/python3 - <<'PY'
import json, os, time
from pathlib import Path

WS = Path(os.environ["WS"])
RUN_ID = os.environ.get("RUN_ID","").strip().strip("\"'") or time.strftime("%Y%m%d_%H%M%S")

MET = WS / "metrics" / "day04" / RUN_ID
FAIL = WS / "failures"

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

## Evidence
- step6: metrics/day04/{RUN_ID}/step6_metrics_report.json
- final: metrics/day04/{RUN_ID}/metrics_report.json
- logs:
  - artifacts/day04/{RUN_ID}/logs/skill_server.log
  - artifacts/day04/{RUN_ID}/logs/orchestrator.log
""", encoding="utf-8")
print(f"[DONE] wrote failure case: {readme}")
PY

echo "==[12] graceful stop server we started =="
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
