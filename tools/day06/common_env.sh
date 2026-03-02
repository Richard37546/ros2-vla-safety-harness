#!/usr/bin/env bash
# This file is meant to be SOURCED. Avoid `set -eo pipefail` here.

export WS_ROOT="${WS_ROOT:-}"

# Auto-detect repo root if WS_ROOT not provided
if [ -z "$WS_ROOT" ]; then
  _SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  WS_ROOT="$(git -C "$_SD" rev-parse --show-toplevel 2>/dev/null || true)"
  if [ -z "$WS_ROOT" ]; then
    WS_ROOT="$_SD/../.."
  fi
  WS_ROOT="$(cd "$WS_ROOT" && pwd)"
fi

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

  export COLCON_TRACE="${COLCON_TRACE:-}"

  if ! command -v ros2 >/dev/null 2>&1; then
    local ros_setup=""
    if [[ -n "${ROS_DISTRO:-}" && -f "/opt/ros/${ROS_DISTRO}/setup.bash" ]]; then
      ros_setup="/opt/ros/${ROS_DISTRO}/setup.bash"
    elif [[ -f "/opt/ros/humble/setup.bash" ]]; then
      ros_setup="/opt/ros/humble/setup.bash"
    fi
    if [[ -n "$ros_setup" ]]; then
      _with_nounset_off source "$ros_setup"
    fi
  fi

  if ! command -v ros2 >/dev/null 2>&1; then
    echo "[FATAL] ros2 not found. Please source /opt/ros/<distro>/setup.bash first." >&2
    return 1
  fi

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
