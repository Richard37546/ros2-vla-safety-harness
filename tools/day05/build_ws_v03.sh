#!/usr/bin/env bash
set -e
set -o pipefail
source /root/ros2_ws_real/tools/day05/common_env.sh
sanitize_env
cd /root/ros2_ws_real

colcon build --symlink-install \
  --cmake-args -DPython3_EXECUTABLE=/usr/bin/python3

echo "[OK] build done"
