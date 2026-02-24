#!/usr/bin/env bash
set -euo pipefail

WS=/root/ros2_ws_real
cd "$WS"

echo "=== [G0] env sanity (should not be conda) ==="
echo "PATH=$PATH" | tr ":" "\n" | head -n 8
echo "CONDA_PREFIX=${CONDA_PREFIX-<unset>}"
echo "PYTHONPATH=${PYTHONPATH-<unset>}"

echo "=== [G1] source ROS2 (safe even if set -u) ==="
set +u
source /opt/ros/humble/setup.bash
[ -f "$WS/install/setup.bash" ] && source "$WS/install/setup.bash"
set -u
command -v ros2 >/dev/null 2>&1 || { echo "[FATAL] ros2 not found after source"; exit 10; }
echo "[OK] ros2 available: $(command -v ros2)"

echo "=== [G2] ros graph must be alive (/robot/state must exist) ==="
if ! ros2 topic list 2>/dev/null | grep -q "^/robot/state$"; then
  echo "[FATAL] /robot/state not found. (Bringup not running?)"
  exit 11
fi
echo "[OK] /robot/state exists"

echo "=== [G3] action server count must be 1 ==="
INFO="$(ros2 action info /robot/execute_skill 2>/dev/null || true)"
echo "$INFO"
SCOUNT="$(echo "$INFO" | awk "/Action servers:/ {print \$3}" | head -n1)"
SCOUNT="${SCOUNT:-0}"
if [ "$SCOUNT" != "1" ]; then
  echo "[FATAL] action server_count=$SCOUNT (must be 1). Fix: restart bringup cleanly so only one skill_server remains."
  exit 12
fi
echo "[OK] action server_count=1"

echo "=== [G4] OpenVLA URL must be reachable (no Connection refused) ==="
# prefer OPENVLA_URL if set; else default to your hand_run day07 server port 8008
URL="${OPENVLA_URL-}"
if [ -z "${URL}" ]; then
  URL="http://127.0.0.1:8008/act_contract"
fi
echo "OPENVLA_URL=$URL"

# health endpoint (best-effort)
curl -fsS http://127.0.0.1:8008/health >/dev/null 2>&1 && echo "[OK] /health reachable" || echo "[WARN] /health not reachable (may be fine if only /act_contract is exposed)"

# act_contract must return 200
CODE="$(python3 - <<PY
import urllib.request, urllib.error, json, sys
url="$URL"
req=urllib.request.Request(url, method="POST")
req.add_header("Content-Type","application/json")
data=json.dumps({"instruction":"hold","obs":{"t":0,"joint_names":[],"pos":[],"vel":[],"eff":[]}}).encode()
try:
    r=urllib.request.urlopen(req, data=data, timeout=2)
    print(r.status)
except Exception as e:
    print("ERR:"+repr(e))
PY
)"
echo "act_contract_probe=$CODE"
if echo "$CODE" | grep -q "^ERR:"; then
  echo "[FATAL] OpenVLA probe failed: $CODE"
  exit 13
fi
if [ "$CODE" != "200" ]; then
  echo "[FATAL] OpenVLA returned non-200: $CODE"
  exit 14
fi
echo "[OK] OpenVLA probe 200"

echo "=== [PASS] preflight gate all green ==="
