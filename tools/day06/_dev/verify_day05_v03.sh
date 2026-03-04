#!/usr/bin/env bash
set -eo pipefail

source /root/ros2_ws_real/tools/day06/common_env.sh
sanitize_env

DAY5_DIR="/root/ros2_ws_real/metrics/day05"
if [[ ! -d "$DAY5_DIR" ]]; then
  echo "[FAIL] $DAY5_DIR not found. Day5 metrics missing."
  exit 1
fi

LATEST_RUN="$(ls -1dt "$DAY5_DIR"/* 2>/dev/null | head -n 1 || true)"
if [[ -z "$LATEST_RUN" ]]; then
  echo "[FAIL] No runs found in $DAY5_DIR"
  exit 1
fi

echo "[INFO] Latest Day5 run: $LATEST_RUN"

REQ_FILES=(
  "metrics_report_v03.json"
)

for f in "${REQ_FILES[@]}"; do
  if [[ ! -f "$LATEST_RUN/$f" ]]; then
    echo "[FAIL] Missing: $LATEST_RUN/$f"
    exit 1
  fi
done

# Evidence dir heuristic: accept either cases/*/evidence or evidence at root
if ! ls "$LATEST_RUN"/cases/*/evidence >/dev/null 2>&1; then
  if [[ ! -d "$LATEST_RUN/evidence" ]]; then
    echo "[WARN] evidence not found under cases/*/evidence or run_root/evidence"
    echo "[WARN] If Day5 evidence chain is incomplete, stop and fix it first."
  fi
fi

echo "[PASS] Day5 baseline artifacts look present."
