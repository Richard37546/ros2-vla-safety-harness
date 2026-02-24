#!/usr/bin/env bash
set -e  # 不用 -u，避免 source 时炸

WS=/root/ros2_ws_real

# anti-conda（最小）
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
unset PYTHONPATH CONDA_PREFIX CONDA_DEFAULT_ENV CONDA_SHLVL

source /opt/ros/humble/setup.bash
source $WS/install/setup.bash

# RUN_ID
if [ -z "${RUN_ID:-}" ]; then
  export RUN_ID="day06_$(date +%Y%m%d_%H%M%S)"
fi

OUT="$WS/metrics/day06/$RUN_ID"
mkdir -p "$OUT"

# gate (3-proc must be ready)
$WS/tools/day06/gate_3proc.sh

# run contract suite (and dump artifacts)
exec /usr/bin/python3 "$WS/tools/day06/regression_contract_suite.py" --out "$OUT"
