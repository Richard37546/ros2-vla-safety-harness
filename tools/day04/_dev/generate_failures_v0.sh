#!/usr/bin/env bash
set -e
WS="${WS:-$(git rev-parse --show-toplevel 2>/dev/null || cd "$(dirname "$0")/../.." WS=/root/ros2_ws_realWS=/root/ros2_ws_real pwd)}"
FAIL=$WS/failures
RID=$(date +%Y%m%d_%H%M%S)
mkdir -p "$FAIL"

export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
unset PYTHONPATH CONDA_PREFIX CONDA_DEFAULT_ENV CONDA_SHLVL
unset AMENT_PREFIX_PATH CMAKE_PREFIX_PATH COLCON_PREFIX_PATH ROS_PACKAGE_PATH
export ROS2CLI_NO_DAEMON=1
source /opt/ros/humble/setup.bash
source "$WS/install/setup.bash" || true
export AMENT_PREFIX_PATH="$WS/install/hand_skill_server:$WS/install/hand_skill_interfaces:$WS/install:$WS/install/hand_orchestrator:${AMENT_PREFIX_PATH:-}"

python3 - <<PY
import os, json, time
from pathlib import Path
import rclpy
from rclpy.action import ActionClient
from hand_skill_interfaces.action import ExecuteSkill

WS="${WS:-$(git rev-parse --show-toplevel 2>/dev/null || cd "$(dirname "$0")/../.." WS="/root/ros2_ws_real"WS="/root/ros2_ws_real" pwd)}"
FAIL=Path(WS)/"failures"
RID=os.environ.get("RID","") or time.strftime("%Y%m%d_%H%M%S")

def write_case(name, goal_kwargs, note):
    d = FAIL / f"day04_case_{name}_{RID}"
    d.mkdir(parents=True, exist_ok=True)
    (d/"goal.json").write_text(json.dumps(goal_kwargs, ensure_ascii=False, indent=2), encoding="utf-8")
    (d/"README.md").write_text(f"""# Failure Case {name} ({RID})

## Repro
- Ensure server running: /robot/execute_skill
- Run generator: tools/day04/generate_failures_v0.sh

## Expected
- Structured failure with clear error_code/error_msg.

## Actual
- See result.json

## Note
{note}
""", encoding="utf-8")
    return d

rclpy.init()
node = rclpy.create_node("failure_gen")
cli = ActionClient(node, ExecuteSkill, "/robot/execute_skill")
if not cli.wait_for_server(timeout_sec=2.0):
    raise SystemExit("Action server not reachable")

def send(goal: ExecuteSkill.Goal, timeout=2.0, cancel_after=None):
    fut = cli.send_goal_async(goal)
    rclpy.spin_until_future_complete(node, fut, timeout_sec=timeout)
    gh = fut.result()
    if gh is None:
        return {"ok": False, "stage":"send_goal_timeout"}
    if not gh.accepted:
        return {"ok": False, "stage":"rejected"}
    if cancel_after is not None:
        # schedule cancel
        t0=time.time()
        while time.time()-t0 < cancel_after:
            rclpy.spin_once(node, timeout_sec=0.05)
        cf = gh.cancel_goal_async()
        rclpy.spin_until_future_complete(node, cf, timeout_sec=1.0)
    rf = gh.get_result_async()
    rclpy.spin_until_future_complete(node, rf, timeout_sec=timeout)
    if rf.result() is None:
        return {"ok": False, "stage":"result_timeout"}
    res = rf.result().result
    return {"ok": bool(res.success), "error_code": int(res.error_code), "error_msg": str(res.error_msg), "detail_json": str(res.detail_json)}

cases = []

# 1) unknown skill -> reject
g=ExecuteSkill.Goal(); g.skill_name="unknown"; g.timeout_sec=1.0
d=write_case("unknown_skill", {"skill_name":"unknown"}, "Expect reject at goal stage.")
cases.append((d,g,1.0,None))

# 2) invalid args mismatch
g=ExecuteSkill.Goal(); g.skill_name="move_to"; g.joint_names=["j1","j2"]; g.joint_positions=[0.1]; g.timeout_sec=1.0
d=write_case("invalid_args", {"skill_name":"move_to","joint_names":["j1","j2"],"joint_positions":[0.1]}, "Expect INVALID_ARG abort.")
cases.append((d,g,2.0,None))

# 3) out of limit
g=ExecuteSkill.Goal(); g.skill_name="move_to"; g.joint_names=["j1"]; g.joint_positions=[999.0]; g.timeout_sec=1.0
d=write_case("out_of_limit", {"skill_name":"move_to","joint_names":["j1"],"joint_positions":[999.0]}, "Expect SAFETY_REJECT abort.")
cases.append((d,g,2.0,None))

# 4) timeout: very small timeout on wave
g=ExecuteSkill.Goal(); g.skill_name="wave"; g.timeout_sec=0.2
d=write_case("timeout", {"skill_name":"wave","timeout_sec":0.2}, "Expect TIMEOUT abort.")
cases.append((d,g,1.0,None))

# 5) cancel: long move_to and cancel quickly
g=ExecuteSkill.Goal(); g.skill_name="move_to"; g.joint_names=["j1"]; g.joint_positions=[0.1]; g.duration_sec=3.0; g.timeout_sec=5.0
d=write_case("cancel", {"skill_name":"move_to","joint_names":["j1"],"joint_positions":[0.1],"duration_sec":3.0}, "Expect CANCELLED.")
cases.append((d,g,5.0,0.3))

for d,g,to,ca in cases:
    res = send(g, timeout=to, cancel_after=ca)
    (d/"result.json").write_text(json.dumps(res, ensure_ascii=False, indent=2), encoding="utf-8")
    print("[CASE]", d.name, "->", res)

node.destroy_node()
rclpy.shutdown()
PY
