#!/usr/bin/env bash
set -euo pipefail

# Workspace root (repo root)
WS="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

# --- 防 conda/miniconda 干扰 ---
# 目的：避免 colcon / CMake / ament / 动态库解析到 conda 的 python / libstdc++
unset CONDA_PREFIX CONDA_DEFAULT_ENV || true
unset LD_LIBRARY_PATH LD_PRELOAD || true
if echo "${PATH:-}" | tr ':' '\n' | grep -q "/root/miniconda3/bin"; then
  export PATH="$(echo "$PATH" | tr ':' '\n' | grep -v "/root/miniconda3/bin" | paste -sd: -)"
fi

# --- 强制使用系统 python3 ---
export COLCON_PYTHON_EXECUTABLE=/usr/bin/python3
export AMENT_PYTHON_EXECUTABLE=/usr/bin/python3
export Python3_EXECUTABLE=/usr/bin/python3

cd "$WS"

# --- source 防 set -u ---
# 目的：有些 setup.bash 会引用未定义变量，set -u 会直接退出
set +u
source /opt/ros/humble/setup.bash
if [ -f install/setup.bash ]; then
  source install/setup.bash
fi
set -u

# --- build + test gate ---
colcon build --symlink-install --merge-install \
  --cmake-args -DPython3_EXECUTABLE=/usr/bin/python3

colcon test
colcon test-result --verbose
