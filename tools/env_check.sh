#!/usr/bin/env bash
set -euo pipefail

echo "== env_check: ROS2 Humble + workspace sanity =="

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if git -C "${SCRIPT_DIR}" rev-parse --show-toplevel >/dev/null 2>&1; then
  REPO_ROOT="$(git -C "${SCRIPT_DIR}" rev-parse --show-toplevel)"
else
  REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
fi

echo "[info] repo_root: ${REPO_ROOT}"
cd "${REPO_ROOT}"

if command -v ros2 >/dev/null 2>&1; then
  echo "[ok] ros2 command found: $(command -v ros2)"
else
  echo "[err] ros2 command NOT found."
  echo "      Fix:"
  echo "        source /opt/ros/humble/setup.bash"
  exit 1
fi

ROS_DISTRO_VAL="${ROS_DISTRO:-}"
if [[ "${ROS_DISTRO_VAL}" == "humble" ]]; then
  echo "[ok] ROS_DISTRO=humble"
else
  echo "[warn] ROS_DISTRO is '${ROS_DISTRO_VAL:-<empty>}' (expected 'humble')."
  echo "      If you haven't sourced ROS2 yet, run:"
  echo "        source /opt/ros/humble/setup.bash"
fi

if [[ -f "${REPO_ROOT}/install/setup.bash" ]]; then
  echo "[ok] workspace install/setup.bash exists (built before)."
  echo "     If your packages are not discoverable, run:"
  echo "       source install/setup.bash"
else
  echo "[warn] install/setup.bash not found (workspace not built yet)."
  echo "      Suggested build:"
  echo "        colcon build --symlink-install --merge-install"
  echo "      Then source:"
  echo "        source install/setup.bash"
fi

echo
echo "== quick diagnostics =="
echo "pwd: $(pwd)"
echo "ROS_DISTRO: ${ROS_DISTRO:-<empty>}"
echo -n "ros2 version: "
ros2 --version 2>/dev/null || echo "<unknown>"

echo
echo "Top-level ROS2 packages (first 10):"
if ! ros2 pkg list >/dev/null 2>&1; then
  echo "[warn] 'ros2 pkg list' failed."
  echo "      Usually you need to source your workspace after build:"
  echo "        source install/setup.bash"
else
  mapfile -t PKGS < <(ros2 pkg list 2>/dev/null || true)
  printf "%s\n" "${PKGS[@]:0:10}"
fi

echo
echo "[done] If something fails above, copy the output back to the issue/Chat."
