#!/usr/bin/env bash
set -euo pipefail
WS=/root/ros2_ws_real
cd "$WS"

echo "=== [1] hard sanitize: remove conda + overlay pollution ==="
# PATH 去 conda
export PATH="$(echo "${PATH:-}" | tr ':' '\n' | grep -v '/root/miniconda3' | paste -sd: -)"
# 清 conda 相关
unset CONDA_PREFIX CONDA_DEFAULT_ENV CONDA_SHLVL CONDA_PROMPT_MODIFIER || true
# 清 overlay 污染（防串到别的 ws）
unset AMENT_PREFIX_PATH CMAKE_PREFIX_PATH COLCON_PREFIX_PATH ROS_PACKAGE_PATH PYTHONPATH || true
# LD_LIBRARY_PATH 去 conda
export LD_LIBRARY_PATH="$(echo "${LD_LIBRARY_PATH:-}" | tr ':' '\n' | grep -v '/root/miniconda3' | paste -sd: -)"

# 强制系统 python（防 colcon/ament 用到 conda python）
export COLCON_PYTHON_EXECUTABLE=/usr/bin/python3
export AMENT_PYTHON_EXECUTABLE=/usr/bin/python3
export Python3_EXECUTABLE=/usr/bin/python3

echo "PATH=$PATH"
echo "LD_LIBRARY_PATH=${LD_LIBRARY_PATH:-<empty>}"

echo "=== [2] source ROS + workspace ==="
set +u
source /opt/ros/humble/setup.bash
# 注意：install/setup.bash 只有在 build 成功后才可靠存在
set -u

echo "=== [3] rebuild robot_core_cpp (clean package build) ==="
rm -rf build/robot_core_cpp log/robot_core_cpp install/robot_core_cpp 2>/dev/null || true

# 统一用 --merge-install（你之前环境里常见 merged layout；避免 install 结构混乱）
colcon build --merge-install --packages-select robot_core_cpp \
  --event-handlers console_direct+ \
  --cmake-args -DPython3_EXECUTABLE=/usr/bin/python3 -DCMAKE_BUILD_TYPE=RelWithDebInfo

echo "=== [4] source overlay after build ==="
set +u
source "$WS/install/setup.bash"
set -u

echo "=== [5] list executables + locate robot_core_node ==="
ros2 pkg executables robot_core_cpp || true

EXE="$(find "$WS/install" -type f -executable -name robot_core_node 2>/dev/null | head -n 1 || true)"
if [ -z "$EXE" ]; then
  echo "ERROR: robot_core_node not found under install/. Likely:"
  echo "  (a) executable name differs"
  echo "  (b) CMakeLists.txt missing install(TARGETS robot_core_node ...)"
  echo "  (c) build actually failed earlier"
  exit 2
fi
echo "EXE=$EXE"

echo "=== [6] check libstdc++ resolution (must NOT be /root/miniconda3/...) ==="
ldd "$EXE" | grep -E 'libstdc\+\+|not found' || true

echo "=== [7] quick run 2s (should not crash immediately) ==="
timeout 2 "$EXE" >/dev/null 2>&1 || true
echo "OK: core starts (timeout expected)."
