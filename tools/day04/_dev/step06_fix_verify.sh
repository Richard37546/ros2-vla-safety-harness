#!/usr/bin/env bash
set -e

WS="${WS:-$(git rev-parse --show-toplevel 2>/dev/null || cd "$(dirname "$0")/../.." WS=/root/ros2_ws_realWS=/root/ros2_ws_real pwd)}"
SRC=$WS/src/hand_orchestrator/hand_orchestrator
MET=$WS/metrics/day04
FAIL=$WS/failures
RID=$(date +%Y%m%d_%H%M%S)

echo "==[0] anti-conda / clean env =="
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
unset PYTHONPATH CONDA_PREFIX CONDA_DEFAULT_ENV CONDA_SHLVL
unset AMENT_PREFIX_PATH CMAKE_PREFIX_PATH COLCON_PREFIX_PATH ROS_PACKAGE_PATH
export ROS2CLI_NO_DAEMON=1
export COLCON_PYTHON_EXECUTABLE=/usr/bin/python3
export AMENT_PYTHON_EXECUTABLE=/usr/bin/python3

echo "==[1] deps =="
apt-get update -y >/dev/null
apt-get install -y python3-yaml >/dev/null

echo "==[2] source ROS underlay + overlay(best effort) =="
source /opt/ros/humble/setup.bash
if [ -f "$WS/install/setup.bash" ]; then
  source "$WS/install/setup.bash" || true
fi
export AMENT_PREFIX_PATH="$WS/install/hand_skill_server:$WS/install/hand_skill_interfaces:$WS/install:${AMENT_PREFIX_PATH:-}"

echo "==[3] locate latest step6 report (if any) =="
LATEST=$(find "$MET" -maxdepth 2 -name step6_metrics_report.json -printf "%T@ %p\n" 2>/dev/null | sort -nr | head -n 1 | awk "{print \$2}")
echo "[latest] ${LATEST:-NONE}"

echo "==[4] patch demo.py: sanitize RUN_ID =="
/usr/bin/python3 - <<PY
from pathlib import Path
p=Path(r"""$SRC/demo.py""")
txt=p.read_text(encoding="utf-8")
old='run_id = os.environ.get("RUN_ID", time.strftime("%Y%m%d_%H%M%S"))'
new='run_id = os.environ.get("RUN_ID", "").strip("\\\"\\\'") or time.strftime("%Y%m%d_%H%M%S")'
if old in txt:
    txt = txt.replace(old, new)
    p.write_text(txt, encoding="utf-8")
    print("[OK] patched RUN_ID parsing")
else:
    print("[INFO] RUN_ID line already patched or differs; skip")
PY

echo "==[5] rebuild hand_orchestrator =="
cd "$WS"
rm -rf build/hand_orchestrator install/hand_orchestrator log/latest_build/hand_orchestrator || true
colcon build --packages-select hand_orchestrator --event-handlers console_direct+ \
  --cmake-args -DPython3_EXECUTABLE=/usr/bin/python3

echo "==[6] run orchestrator_demo with clean RUN_ID =="
source "$WS/install/setup.bash" || true
export AMENT_PREFIX_PATH="$WS/install/hand_skill_server:$WS/install/hand_skill_interfaces:$WS/install:$WS/install/hand_orchestrator:${AMENT_PREFIX_PATH:-}"
export RUN_ID="$RID"

BIN=$(find "$WS/install" -type f -name orchestrator_demo -executable 2>/dev/null | head -n 1)
echo "[bin] $BIN"
"$BIN"

echo "==[7] verify new report path exists =="
NEW="$MET/$RID/step6_metrics_report.json"
if [ -f "$NEW" ]; then
  echo "[PASS] report: $NEW"
else
  echo "[FAIL] report not found: $NEW"
  exit 2
fi

echo "==[8] check failure dir includes run_id (only if created) =="
if [ -d "$FAIL/day04_step6_$RID" ]; then
  echo "[OK] failure dir: $FAIL/day04_step6_$RID"
else
  echo "[INFO] no failure dir created (means at least one call succeeded OR failure path not triggered)"
fi

echo "=== STEP6 FIX+VERIFY DONE ==="
