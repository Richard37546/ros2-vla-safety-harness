#!/usr/bin/env bash
set -euo pipefail

source /root/ros2_ws_real/tools/day06/common_env.sh
sanitize_env

./tools/day06/gate_3proc.sh

echo "[INFO] Running contract tests..."
/usr/bin/python3 tools/day06/contract_test_execute_skill.py
echo "[DONE] Contract tests finished."
