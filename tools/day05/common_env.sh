#!/usr/bin/env bash
# No "set -u" by design (ROS env scripts may reference unset vars)
sanitize_env() {
  # 1) de-conda PATH
  if [[ -n "${PATH:-}" ]]; then
    PATH="$(echo "$PATH" | tr ':' '\n' | grep -v "/root/miniconda3" | paste -sd ':' -)"
    export PATH
  fi

  # 2) kill overlay pollution
  unset AMENT_PREFIX_PATH CMAKE_PREFIX_PATH COLCON_PREFIX_PATH ROS_PACKAGE_PATH PYTHONPATH

  # 3) force system python
  export COLCON_PYTHON_EXECUTABLE=/usr/bin/python3
  export AMENT_PYTHON_EXECUTABLE=/usr/bin/python3

  # 4) ban ros2cli daemon dependency
  export ROS2CLI_NO_DAEMON=1

  # 5) source base + overlay (if exists)
  source /opt/ros/humble/setup.bash
  if [[ -f "/root/ros2_ws_real/install/setup.bash" ]]; then
    source /root/ros2_ws_real/install/setup.bash
  fi
}
