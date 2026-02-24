#!/usr/bin/env bash
set -euo pipefail

# --- 防 conda/miniconda 干扰 ---
# 目的：避免 colcon / CMake / ament 解析到 conda 的 python / cmake
if echo "$PATH" | tr ':' '\n' | grep -q "/root/miniconda3/bin"; then
  export PATH="$(echo "$PATH" | tr ':' '\n' | grep -v "/root/miniconda3/bin" | paste -sd: -)"
fi

# --- 强制使用系统 python3 ---
export COLCON_PYTHON_EXECUTABLE=/usr/bin/python3
export AMENT_PYTHON_EXECUTABLE=/usr/bin/python3
export Python3_EXECUTABLE=/usr/bin/python3

cd /root/ros2_ws_real

# --- source 防 set -u ---
# 目的：有些 setup.bash 会引用未定义变量，set -u 会直接退出
set +u
source /opt/ros/humble/setup.bash
if [ -f install/setup.bash ]; then
  source install/setup.bash
fi
set -u

colcon build --symlink-install \
  --cmake-args -DPython3_EXECUTABLE=/usr/bin/python3

colcon test
colcon test-result --verbose
