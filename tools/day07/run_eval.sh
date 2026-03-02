#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."  # repo root
exec ./hand_py tools/eval/run_eval.py "$@"
