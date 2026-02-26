#!/usr/bin/env bash
set -e
P="${1:-}"
if [ -z "$P" ]; then
  echo "Usage: $0 /root/ros2_ws_real/metrics/day04/<RUN_ID>/step6_metrics_report.json"
  exit 1
fi
python3 - <<PY
import json
p=r"""$P"""
d=json.load(open(p,"r",encoding="utf-8"))
print("run_id:", d.get("run_id"))
print("server_reachable:", d.get("server_reachable"))
calls=d.get("calls",[])
print("num_calls:", len(calls))
if calls:
    last=calls[-1]
    print("last.skill:", last.get("skill"))
    print("last.ok:", last.get("ok"))
    print("last.error_code:", last.get("error_code"))
    print("last.error_msg:", last.get("error_msg"))
    print("last.latency_sec:", last.get("latency_sec"))
PY
