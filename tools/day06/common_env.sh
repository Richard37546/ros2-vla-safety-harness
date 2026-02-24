#!/usr/bin/env bash
# This file is meant to be SOURCED. Avoid `set -eo pipefail` here.

export WS_ROOT="/root/ros2_ws_real"

_print_banner() {
  echo "=============================="
  echo "[env] WS_ROOT=$WS_ROOT"
  echo "[env] PWD=$(pwd)"
  echo "[env] ROS_DISTRO=${ROS_DISTRO:-<unset>}"
  echo "=============================="
}

# Temporarily disable nounset while sourcing ROS/colcon scripts.
_with_nounset_off() {
  local had_nounset=0
  [[ $- == *u* ]] && had_nounset=1
  set +u
  "$@"
  local rc=$?
  ((had_nounset)) && set -u
  return $rc
}

sanitize_env() {
  if [[ ! -d "$WS_ROOT" ]]; then
    echo "[FATAL] WS_ROOT not found: $WS_ROOT" >&2
    return 1
  fi

  # Some setups read COLCON_TRACE; define it to avoid 'unbound variable' in strict shells.
  export COLCON_TRACE="${COLCON_TRACE:-}"

  # Ensure ros2 exists; auto-source ROS if possible
  if ! command -v ros2 >/dev/null 2>&1; then
    local ros_setup=""
    if [[ -n "${ROS_DISTRO:-}" && -f "/opt/ros/${ROS_DISTRO}/setup.bash" ]]; then
      ros_setup="/opt/ros/${ROS_DISTRO}/setup.bash"
    elif [[ -f "/opt/ros/humble/setup.bash" ]]; then
      ros_setup="/opt/ros/humble/setup.bash"
    fi
    if [[ -n "$ros_setup" ]]; then
      _with_nounset_off bash -lc "source '$ros_setup' >/dev/null 2>&1 || true"
      # Actually source into current shell:
      _with_nounset_off source "$ros_setup"
    fi
  fi

  if ! command -v ros2 >/dev/null 2>&1; then
    echo "[FATAL] ros2 not found. Please source /opt/ros/<distro>/setup.bash first." >&2
    return 1
  fi

  # Source workspace overlay (this is where your error came from)
  if [[ -f "$WS_ROOT/install/setup.bash" ]]; then
    _with_nounset_off source "$WS_ROOT/install/setup.bash"
  else
    echo "[WARN] $WS_ROOT/install/setup.bash not found (maybe not built yet)." >&2
  fi

  _print_banner

  if [[ "${REQUIRE_RUN_ID:-0}" == "1" && -z "${RUN_ID:-}" ]]; then
    echo "[FATAL] RUN_ID is empty. Use: export RUN_ID=..." >&2
    return 1
  fi

  return 0
}
