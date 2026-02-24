#!/usr/bin/env bash
set -e
set -o pipefail

WS="/root/ros2_ws_real"
DAY="day05"
RUN_ID="${RUN_ID:-$(date -u +%Y%m%d_%H%M%S)}"

mkdir -p "${WS}/tools/${DAY}" \
         "${WS}/artifacts/${DAY}/${RUN_ID}" \
         "${WS}/metrics/${DAY}/${RUN_ID}" \
         "${WS}/failures/cases_v0.1" \
         "${WS}/docs"

# ---- common env guard (per your hard rules) ----
cat > "${WS}/tools/${DAY}/common_env.sh" <<'EOF'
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
EOF
chmod +x "${WS}/tools/${DAY}/common_env.sh"

# ---- config v0.3 ----
cat > "${WS}/tools/${DAY}/config_v03.yaml" <<'EOF'
schema_version: "0.3"
workspace: "/root/ros2_ws_real"

# policy slot
policy: "rule"         # rule | model
model_policy_placeholder: true

# action endpoint
action_name: "/robot/execute_skill"
action_type: "AUTO"    # AUTO => try `ros2 action list -t` at runtime

# default goal semantics (best-effort; will set only if fields exist)
skill_name: "AUTO"     # AUTO => try to infer from src/ or day04 metrics; else user must set
params_json: "{}"

# guards / reliability (MUST be in orchestrator common layer, not in policy)
guard:
  goal_timeout_s: 8.0
  wait_server_timeout_s: 5.0
  retry_max: 1
  retry_backoff_s: 0.5
  min_interval_s: 0.2
  fallback_skill_name: "AUTO"   # if AUTO, equals resolved skill_name
  cancel_after_s: 0.0           # 0 => no cancel (used by failure cases)

# metrics thresholds (loose gate for future CI)
thresholds:
  state_hz_min: 20.0
  action_latency_p95_ms_max: 2000.0
  timeouts_max: 0
  cancels_max: 0
  action_errors_max: 0
EOF

# ---- package: robot_orchestrator_v03 (ament_python) ----
PKG="${WS}/src/robot_orchestrator_v03"
mkdir -p "${PKG}/robot_orchestrator_v03/policy" "${PKG}/resource"

cat > "${PKG}/package.xml" <<'EOF'
<?xml version="1.0"?>
<package format="3">
  <name>robot_orchestrator_v03</name>
  <version>0.3.0</version>
  <description>v0.3 orchestrator with policy slot + metrics pipeline (rule baseline, model placeholder).</description>
  <maintainer email="unknown@example.com">unknown</maintainer>
  <license>Apache-2.0</license>

  <buildtool_depend>ament_python</buildtool_depend>

  <exec_depend>rclpy</exec_depend>
  <exec_depend>sensor_msgs</exec_depend>
  <exec_depend>trajectory_msgs</exec_depend>
  <exec_depend>action_msgs</exec_depend>

  <!-- yaml is usually present as python3-yaml; we fail loud if missing -->
</package>
EOF

cat > "${PKG}/setup.cfg" <<'EOF'
[develop]
script_dir=$base/lib/robot_orchestrator_v03
[install]
install_scripts=$base/lib/robot_orchestrator_v03
EOF

cat > "${PKG}/setup.py" <<'EOF'
from setuptools import setup, find_packages

package_name = "robot_orchestrator_v03"

setup(
    name=package_name,
    version="0.3.0",
    packages=find_packages(exclude=["test"]),
    data_files=[
        ("share/ament_index/resource_index/packages", ["resource/" + package_name]),
        ("share/" + package_name, ["package.xml"]),
    ],
    install_requires=["setuptools"],
    zip_safe=True,
    maintainer="unknown",
    maintainer_email="unknown@example.com",
    description="v0.3 orchestrator with policy slot + metrics pipeline.",
    license="Apache-2.0",
    entry_points={
        "console_scripts": [
            "regression_v03 = robot_orchestrator_v03.cli:main",
        ],
    },
)
EOF

touch "${PKG}/resource/robot_orchestrator_v03"

cat > "${PKG}/robot_orchestrator_v03/__init__.py" <<'EOF'
__all__ = []
EOF

cat > "${PKG}/robot_orchestrator_v03/policy/__init__.py" <<'EOF'
from .base import Policy, SkillCall
from .rule_policy import RulePolicy
from .model_policy import ModelPolicy
EOF

cat > "${PKG}/robot_orchestrator_v03/policy/base.py" <<'EOF'
from dataclasses import dataclass
from typing import Dict, Any, Protocol

@dataclass
class SkillCall:
    skill_name: str
    params_json: str = "{}"
    meta: Dict[str, Any] = None

class Policy(Protocol):
    def decide(self, context: Dict[str, Any]) -> SkillCall:
        ...
EOF

cat > "${PKG}/robot_orchestrator_v03/policy/rule_policy.py" <<'EOF'
from typing import Dict, Any
from .base import SkillCall

class RulePolicy:
    """
    Rule baseline: purely config-driven (no hidden logic).
    Returns (skill_name, params_json) resolved by CLI.
    """
    def __init__(self, resolved_skill_name: str, resolved_params_json: str):
        self._skill_name = resolved_skill_name
        self._params_json = resolved_params_json

    def decide(self, context: Dict[str, Any]) -> SkillCall:
        return SkillCall(skill_name=self._skill_name, params_json=self._params_json, meta={"policy": "rule"})
EOF

cat > "${PKG}/robot_orchestrator_v03/policy/model_policy.py" <<'EOF'
from typing import Dict, Any
from .base import SkillCall

class ModelPolicy:
    """
    Placeholder for Day7 OpenVLA slot-in.
    Must exist today; must NOT touch joint-level details.
    """
    def decide(self, context: Dict[str, Any]) -> SkillCall:
        raise NotImplementedError("ModelPolicy placeholder: no model connected yet (expected on Day7).")
EOF

cat > "${PKG}/robot_orchestrator_v03/metrics_schema.py" <<'EOF'
from __future__ import annotations
from dataclasses import dataclass, asdict
from typing import Any, Dict, List, Optional
import time
import json
import os
import platform
import subprocess

def _git_commit(workspace: str) -> str:
    try:
        out = subprocess.check_output(["git", "-C", workspace, "rev-parse", "--short", "HEAD"], stderr=subprocess.DEVNULL)
        return out.decode().strip()
    except Exception:
        return "unknown"

def now_utc_iso() -> str:
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())

def percentile(xs: List[float], p: float) -> Optional[float]:
    if not xs:
        return None
    ys = sorted(xs)
    k = int(round((len(ys) - 1) * p))
    k = max(0, min(k, len(ys) - 1))
    return ys[k]

def build_report(
    workspace: str,
    run_id: str,
    config: Dict[str, Any],
    state_hz: Optional[float],
    action_lat_ms: List[float],
    counts: Dict[str, int],
    thresholds: Dict[str, Any],
    notes: List[str],
) -> Dict[str, Any]:
    p50 = percentile(action_lat_ms, 0.50)
    p95 = percentile(action_lat_ms, 0.95)

    # gate
    checks = {}
    def check(name: str, ok: bool, detail: Dict[str, Any]):
        checks[name] = {"pass": bool(ok), **detail}

    if state_hz is None:
        check("state_hz", False, {"observed": None, "threshold_min": thresholds.get("state_hz_min")})
    else:
        check("state_hz", state_hz >= float(thresholds.get("state_hz_min", 0.0)),
              {"observed": state_hz, "threshold_min": float(thresholds.get("state_hz_min", 0.0))})

    if p95 is None:
        check("action_latency_p95_ms", False, {"p95": None, "threshold_max": thresholds.get("action_latency_p95_ms_max")})
    else:
        check("action_latency_p95_ms", p95 <= float(thresholds.get("action_latency_p95_ms_max", 1e18)),
              {"p50": p50, "p95": p95, "threshold_max": float(thresholds.get("action_latency_p95_ms_max", 1e18))})

    # counts
    for k, vmax_key in [("timeouts", "timeouts_max"), ("cancels", "cancels_max"), ("action_errors", "action_errors_max")]:
        vmax = int(thresholds.get(vmax_key, 0))
        val = int(counts.get(k, 0))
        check(k, val <= vmax, {"observed": val, "threshold_max": vmax})

    overall_pass = all(v["pass"] for v in checks.values())

    report = {
        "schema_version": "0.3",
        "run_id": run_id,
        "timestamp_utc": now_utc_iso(),
        "version": {
            "workspace": workspace,
            "git_commit": _git_commit(workspace),
            "ros_distro": os.environ.get("ROS_DISTRO", "unknown"),
            "python": platform.python_version(),
            "uname": platform.platform(),
        },
        "config_summary": {
            "policy": config.get("policy"),
            "action_name": config.get("action_name"),
            "action_type": config.get("action_type_resolved"),
            "skill_name": config.get("skill_name_resolved"),
            "goal_timeout_s": config.get("guard", {}).get("goal_timeout_s"),
            "retry_max": config.get("guard", {}).get("retry_max"),
        },
        "metrics": {
            "state_hz": state_hz,
            "action_latency_ms": {"p50": p50, "p95": p95, "n": len(action_lat_ms)},
            "counts": counts,
            "checks": checks,
        },
        "pass": overall_pass,
        "notes": notes,
    }
    return report
EOF

cat > "${PKG}/robot_orchestrator_v03/cli.py" <<'EOF'
from __future__ import annotations
import argparse
import os
import sys
import json
import time
import importlib
import subprocess
from typing import Any, Dict, List, Optional

import rclpy
from rclpy.node import Node
from rclpy.action import ActionClient
from action_msgs.msg import GoalStatusArray
from sensor_msgs.msg import JointState

from .policy import RulePolicy, ModelPolicy
from .metrics_schema import build_report

def _load_yaml(path: str) -> Dict[str, Any]:
    try:
        import yaml  # type: ignore
    except Exception:
        raise RuntimeError("Missing python yaml. Install: apt-get update && apt-get install -y python3-yaml")
    with open(path, "r", encoding="utf-8") as f:
        return yaml.safe_load(f)

def _resolve_action_type(action_name: str) -> str:
    # Uses ros2 CLI, but ROS2CLI_NO_DAEMON should be set by your shell scripts
    out = subprocess.check_output(["ros2", "action", "list", "-t"], text=True)
    for line in out.splitlines():
        # format: /name [pkg/action/Type]
        if line.startswith(action_name + " "):
            left = line.split("[", 1)[1].split("]", 1)[0].strip()
            return left
    raise RuntimeError(f"Cannot resolve action_type for {action_name}. Is the action server running?")

def _import_action_type(type_str: str):
    # type_str: pkg/action/Name
    if "/action/" not in type_str:
        raise ValueError(f"Bad action type string: {type_str}")
    pkg, name = type_str.split("/action/")
    mod = importlib.import_module(f"{pkg}.action")
    return getattr(mod, name)

def _infer_skill_name(workspace: str) -> Optional[str]:
    # best-effort: grep source for goal.skill_name = "xxx"
    try:
        out = subprocess.check_output(
            ["bash", "-lc", f"grep -R \"skill_name\\s*=\\s*['\\\"]\" -n {workspace}/src 2>/dev/null | head -n 1"],
            text=True
        ).strip()
        if not out:
            return None
        # ...: goal.skill_name = "xxx"
        import re
        m = re.search(r"skill_name\\s*=\\s*['\\\"]([^'\\\"]+)['\\\"]", out)
        return m.group(1) if m else None
    except Exception:
        return None

class RegressionNode(Node):
    def __init__(self):
        super().__init__("regression_v03")
        self._state_times: List[float] = []
        self._sub = self.create_subscription(JointState, "/robot/state", self._on_state, 10)
        self._goal_status: Optional[int] = None
        self._action_errors: int = 0

    def _on_state(self, msg: JointState):
        self._state_times.append(time.time())

    def compute_state_hz(self, window_s: float = 2.0) -> Optional[float]:
        if len(self._state_times) < 2:
            return None
        t0 = self._state_times[0]
        t1 = self._state_times[-1]
        dt = max(1e-6, (t1 - t0))
        return (len(self._state_times) - 1) / dt

def _set_goal_fields(goal_obj, skill_name: str, params_json: str) -> Dict[str, Any]:
    """
    Only sets fields if they exist. Returns what was set (for transparency).
    """
    set_map = {}
    fields = {}
    if hasattr(goal_obj, "get_fields_and_field_types"):
        fields = goal_obj.get_fields_and_field_types()

    # common patterns
    for key in ["skill_name", "name", "skill"]:
        if key in fields:
            try:
                setattr(goal_obj, key, skill_name)
                set_map[key] = skill_name
                break
            except Exception:
                pass

    for key in ["params_json", "parameters_json", "params", "parameters"]:
        if key in fields:
            try:
                setattr(goal_obj, key, params_json)
                set_map[key] = params_json
                break
            except Exception:
                pass

    return set_map

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", required=True)
    ap.add_argument("--run-id", required=True)
    ap.add_argument("--policy", choices=["rule", "model"], default=None)
    args = ap.parse_args()

    cfg = _load_yaml(args.config)
    if args.policy is not None:
        cfg["policy"] = args.policy

    workspace = cfg.get("workspace", "/root/ros2_ws_real")
    action_name = cfg.get("action_name", "/robot/execute_skill")
    action_type = cfg.get("action_type", "AUTO")
    if action_type == "AUTO":
        action_type = _resolve_action_type(action_name)

    skill_name = cfg.get("skill_name", "AUTO")
    if skill_name == "AUTO":
        inferred = _infer_skill_name(workspace)
        skill_name = inferred if inferred else "PLEASE_SET_SKILL_NAME"

    guard = cfg.get("guard", {})
    if guard.get("fallback_skill_name", "AUTO") == "AUTO":
        guard["fallback_skill_name"] = skill_name

    # resolved summary for report
    cfg["action_type_resolved"] = action_type
    cfg["skill_name_resolved"] = skill_name

    ActionT = _import_action_type(action_type)

    rclpy.init()
    node = RegressionNode()

    # observe state (real subscribe gate; NOT `ros2 topic echo`)
    t_start_obs = time.time()
    while time.time() - t_start_obs < 2.0 and len(node._state_times) < 2:
        rclpy.spin_once(node, timeout_sec=0.1)

    state_hz = node.compute_state_hz()

    # action client
    client = ActionClient(node, ActionT, action_name)
    if not client.wait_for_server(timeout_sec=float(guard.get("wait_server_timeout_s", 5.0))):
        notes = [f"Action server not available: {action_name}. Bringup must be running."]
        report = build_report(
            workspace=workspace,
            run_id=args.run_id,
            config=cfg,
            state_hz=state_hz,
            action_lat_ms=[],
            counts={"timeouts": 1, "cancels": 0, "action_errors": 1, "exceptions": 0},
            thresholds=cfg.get("thresholds", {}),
            notes=notes,
        )
        out_path = os.path.join(workspace, "metrics", "day05", args.run_id, "metrics_report_v03.json")
        os.makedirs(os.path.dirname(out_path), exist_ok=True)
        with open(out_path, "w", encoding="utf-8") as f:
            json.dump(report, f, indent=2, ensure_ascii=False)
        print(f"[v0.3] report => {out_path}")
        rclpy.shutdown()
        return 2

    # policy slot
    policy_name = cfg.get("policy", "rule")
    if policy_name == "rule":
        policy = RulePolicy(skill_name, cfg.get("params_json", "{}"))
    else:
        policy = ModelPolicy()

    counts = {"timeouts": 0, "cancels": 0, "action_errors": 0, "exceptions": 0}
    lat_ms: List[float] = []
    notes: List[str] = []

    # guards (common layer)
    retry_max = int(guard.get("retry_max", 0))
    backoff = float(guard.get("retry_backoff_s", 0.5))
    min_interval = float(guard.get("min_interval_s", 0.0))
    goal_timeout = float(guard.get("goal_timeout_s", 8.0))
    cancel_after = float(guard.get("cancel_after_s", 0.0))
    fallback_skill = str(guard.get("fallback_skill_name", skill_name))

    last_t = 0.0
    def exec_once(use_fallback: bool) -> bool:
        nonlocal last_t
        now = time.time()
        if min_interval > 0 and (now - last_t) < min_interval:
            time.sleep(min_interval - (now - last_t))
        last_t = time.time()

        try:
            context = {"state_hz": state_hz}
            call = policy.decide(context)
            if use_fallback:
                call.skill_name = fallback_skill

            goal = ActionT.Goal()
            set_map = _set_goal_fields(goal, call.skill_name, call.params_json)
            cfg["goal_fields_set"] = set_map

            t0 = time.time()
            send_fut = client.send_goal_async(goal)
            rclpy.spin_until_future_complete(node, send_fut, timeout_sec=goal_timeout)
            if not send_fut.done():
                counts["timeouts"] += 1
                notes.append("send_goal_async timeout")
                return False

            goal_handle = send_fut.result()
            if goal_handle is None or not goal_handle.accepted:
                counts["action_errors"] += 1
                notes.append("goal rejected by server")
                return False

            # optional cancel (for failure cases)
            if cancel_after > 0:
                time.sleep(cancel_after)
                cancel_fut = goal_handle.cancel_goal_async()
                rclpy.spin_until_future_complete(node, cancel_fut, timeout_sec=goal_timeout)

            res_fut = goal_handle.get_result_async()
            rclpy.spin_until_future_complete(node, res_fut, timeout_sec=goal_timeout)
            if not res_fut.done():
                counts["timeouts"] += 1
                notes.append("get_result_async timeout")
                return False

            t1 = time.time()
            lat_ms.append((t1 - t0) * 1000.0)

            result = res_fut.result()
            # ROS2 action result object usually has: status, result
            status = getattr(result, "status", None)
            if status is not None:
                # action_msgs/GoalStatus: SUCCEEDED=4, CANCELED=5, ABORTED=6
                if int(status) == 5:
                    counts["cancels"] += 1
                    return False
                if int(status) != 4:
                    counts["action_errors"] += 1
                    return False

            # inspect result fields for error_code/success
            inner = getattr(result, "result", None)
            if inner is not None and hasattr(inner, "get_fields_and_field_types"):
                fs = inner.get_fields_and_field_types()
                if "error_code" in fs:
                    ec = int(getattr(inner, "error_code"))
                    if ec != 0:
                        counts["action_errors"] += 1
                        notes.append(f"error_code={ec}")
                        return False
                if "success" in fs:
                    ok = bool(getattr(inner, "success"))
                    if not ok:
                        counts["action_errors"] += 1
                        notes.append("success=false")
                        return False
            return True
        except NotImplementedError as e:
            counts["exceptions"] += 1
            notes.append(str(e))
            return False
        except Exception as e:
            counts["exceptions"] += 1
            notes.append(repr(e))
            return False

    ok = False
    for attempt in range(retry_max + 1):
        ok = exec_once(use_fallback=False)
        if ok:
            break
        if attempt < retry_max:
            time.sleep(backoff)

    # fallback attempt (optional, counts as action_errors if fails)
    if not ok and fallback_skill and fallback_skill != skill_name:
        ok = exec_once(use_fallback=True)

    report = build_report(
        workspace=workspace,
        run_id=args.run_id,
        config=cfg,
        state_hz=state_hz,
        action_lat_ms=lat_ms,
        counts=counts,
        thresholds=cfg.get("thresholds", {}),
        notes=notes,
    )

    out_path = os.path.join(workspace, "metrics", "day05", args.run_id, "metrics_report_v03.json")
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(report, f, indent=2, ensure_ascii=False)

    print(f"[v0.3] policy={policy_name} pass={report['pass']} report => {out_path}")
    rclpy.shutdown()
    return 0 if report["pass"] else 1
EOF

# ---- day05 runner scripts ----
cat > "${WS}/tools/${DAY}/build_ws_v03.sh" <<'EOF'
#!/usr/bin/env bash
set -e
set -o pipefail
source /root/ros2_ws_real/tools/day05/common_env.sh
sanitize_env
cd /root/ros2_ws_real

colcon build --symlink-install \
  --cmake-args -DPython3_EXECUTABLE=/usr/bin/python3

echo "[OK] build done"
EOF
chmod +x "${WS}/tools/${DAY}/build_ws_v03.sh"

cat > "${WS}/tools/${DAY}/run_regression_v03.sh" <<'EOF'
#!/usr/bin/env bash
set -e
set -o pipefail
RUN_ID="${RUN_ID:-$(date -u +%Y%m%d_%H%M%S)}"

source /root/ros2_ws_real/tools/day05/common_env.sh
sanitize_env
cd /root/ros2_ws_real

# disk-level evidence paths
EXEC="/root/ros2_ws_real/install/robot_orchestrator_v03/lib/robot_orchestrator_v03/regression_v03"
if [[ ! -x "$EXEC" ]]; then
  echo "[FATAL] missing executable: $EXEC"
  exit 2
fi

POLICY="${1:-rule}"  # rule|model
CFG="/root/ros2_ws_real/tools/day05/config_v03.yaml"

mkdir -p "/root/ros2_ws_real/artifacts/day05/${RUN_ID}" "/root/ros2_ws_real/metrics/day05/${RUN_ID}"

# save environment snapshot as evidence
env | sort > "/root/ros2_ws_real/artifacts/day05/${RUN_ID}/env.txt"

"$EXEC" --config "$CFG" --run-id "$RUN_ID" --policy "$POLICY" \
  | tee "/root/ros2_ws_real/artifacts/day05/${RUN_ID}/regression_stdout.txt"

echo "[OK] metrics => /root/ros2_ws_real/metrics/day05/${RUN_ID}/metrics_report_v03.json"
EOF
chmod +x "${WS}/tools/${DAY}/run_regression_v03.sh"

# ---- failures v0.1 generator (5 cases) ----
cat > "${WS}/tools/${DAY}/make_failures_v01.sh" <<'EOF'
#!/usr/bin/env bash
set -e
set -o pipefail

BASE="/root/ros2_ws_real/failures/cases_v0.1"
DAY="day05"
TS="$(date -u +%Y%m%d_%H%M%S)"

mk_case () {
  local case_id="$1"
  local tag="$2"
  local desc="$3"
  mkdir -p "${BASE}/${case_id}/evidence" "${BASE}/${case_id}"
  cat > "${BASE}/${case_id}/README.md" <<EOT
# ${case_id}
- tag: ${tag}
- description: ${desc}

## Expected
- See repro.sh

## Actual
- See evidence/*

## Root cause
- (Fill after you confirm)

## Fix
- (Fill after you confirm)

## Regression evidence
- fail: evidence/fail_metrics_report.json
- pass: evidence/pass_metrics_report.json
EOT
}

# Case 1: invalid skill -> action error (mapping/skill)
CID="case_${TS}_01_invalid_skill"
mk_case "$CID" "mapping/skill" "Set skill_name invalid => expect goal rejected or action error_code != 0"
cat > "${BASE}/${CID}/repro.sh" <<'EOT'
#!/usr/bin/env bash
set -e
set -o pipefail
cd /root/ros2_ws_real
# fail run: set skill_name to invalid (no file edit; temporary override via env+sed copy)
TMP="/tmp/config_fail_invalid_skill.yaml"
cp tools/day05/config_v03.yaml "$TMP"
sed -i 's/^skill_name:.*$/skill_name: "__INVALID__"/' "$TMP"
RUN_ID="fail_invalid_skill_$(date -u +%Y%m%d_%H%M%S)"
source tools/day05/common_env.sh; sanitize_env
EXEC="install/robot_orchestrator_v03/lib/robot_orchestrator_v03/regression_v03"
"$EXEC" --config "$TMP" --run-id "$RUN_ID" --policy rule || true
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "failures/cases_v0.1/'"$CID"'/evidence/fail_metrics_report.json"

# pass run: restore AUTO skill_name (or your real skill)
RUN_ID="pass_invalid_skill_$(date -u +%Y%m%d_%H%M%S)"
"$EXEC" --config tools/day05/config_v03.yaml --run-id "$RUN_ID" --policy rule
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "failures/cases_v0.1/'"$CID"'/evidence/pass_metrics_report.json"
EOT
chmod +x "${BASE}/${CID}/repro.sh"

# Case 2: too tight timeout -> timeout (timing/timeout)
CID="case_${TS}_02_timeout"
mk_case "$CID" "timing/timeout" "Set goal_timeout_s tiny => expect timeout count > 0"
cat > "${BASE}/${CID}/repro.sh" <<'EOT'
#!/usr/bin/env bash
set -e
set -o pipefail
cd /root/ros2_ws_real
TMP="/tmp/config_fail_timeout.yaml"
cp tools/day05/config_v03.yaml "$TMP"
sed -i 's/goal_timeout_s:.*$/goal_timeout_s: 0.01/' "$TMP"
RUN_ID="fail_timeout_$(date -u +%Y%m%d_%H%M%S)"
source tools/day05/common_env.sh; sanitize_env
EXEC="install/robot_orchestrator_v03/lib/robot_orchestrator_v03/regression_v03"
"$EXEC" --config "$TMP" --run-id "$RUN_ID" --policy rule || true
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "failures/cases_v0.1/'"$CID"'/evidence/fail_metrics_report.json"

RUN_ID="pass_timeout_$(date -u +%Y%m%d_%H%M%S)"
"$EXEC" --config tools/day05/config_v03.yaml --run-id "$RUN_ID" --policy rule
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "failures/cases_v0.1/'"$CID"'/evidence/pass_metrics_report.json"
EOT
chmod +x "${BASE}/${CID}/repro.sh"

# Case 3: cancel -> canceled (cancel/semantics)
CID="case_${TS}_03_cancel"
mk_case "$CID" "cancel/semantics" "Set cancel_after_s > 0 => expect status=CANCELED or cancels count > 0"
cat > "${BASE}/${CID}/repro.sh" <<'EOT'
#!/usr/bin/env bash
set -e
set -o pipefail
cd /root/ros2_ws_real
TMP="/tmp/config_fail_cancel.yaml"
cp tools/day05/config_v03.yaml "$TMP"
# inject cancel_after_s to 0.1s
sed -i 's/cancel_after_s:.*$/cancel_after_s: 0.1/' "$TMP"
RUN_ID="fail_cancel_$(date -u +%Y%m%d_%H%M%S)"
source tools/day05/common_env.sh; sanitize_env
EXEC="install/robot_orchestrator_v03/lib/robot_orchestrator_v03/regression_v03"
"$EXEC" --config "$TMP" --run-id "$RUN_ID" --policy rule || true
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "failures/cases_v0.1/'"$CID"'/evidence/fail_metrics_report.json"

RUN_ID="pass_cancel_$(date -u +%Y%m%d_%H%M%S)"
"$EXEC" --config tools/day05/config_v03.yaml --run-id "$RUN_ID" --policy rule
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "failures/cases_v0.1/'"$CID"'/evidence/pass_metrics_report.json"
EOT
chmod +x "${BASE}/${CID}/repro.sh"

# Case 4: gate fail (metrics/threshold) - reproducible even if system OK
CID="case_${TS}_04_gate_fail"
mk_case "$CID" "metrics/gate" "Set state_hz_min absurdly high => expect pass=false (tests pipeline gate)"
cat > "${BASE}/${CID}/repro.sh" <<'EOT'
#!/usr/bin/env bash
set -e
set -o pipefail
cd /root/ros2_ws_real
TMP="/tmp/config_fail_gate.yaml"
cp tools/day05/config_v03.yaml "$TMP"
sed -i 's/state_hz_min:.*$/state_hz_min: 100000.0/' "$TMP"
RUN_ID="fail_gate_$(date -u +%Y%m%d_%H%M%S)"
source tools/day05/common_env.sh; sanitize_env
EXEC="install/robot_orchestrator_v03/lib/robot_orchestrator_v03/regression_v03"
"$EXEC" --config "$TMP" --run-id "$RUN_ID" --policy rule || true
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "failures/cases_v0.1/'"$CID"'/evidence/fail_metrics_report.json"

RUN_ID="pass_gate_$(date -u +%Y%m%d_%H%M%S)"
"$EXEC" --config tools/day05/config_v03.yaml --run-id "$RUN_ID" --policy rule
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "failures/cases_v0.1/'"$CID"'/evidence/pass_metrics_report.json"
EOT
chmod +x "${BASE}/${CID}/repro.sh"

# Case 5: model placeholder (policy/model) - ensures clear failure semantics
CID="case_${TS}_05_model_placeholder"
mk_case "$CID" "policy/model" "Run with --policy model => should fail with NotImplementedError (expected today)"
cat > "${BASE}/${CID}/repro.sh" <<'EOT'
#!/usr/bin/env bash
set -e
set -o pipefail
cd /root/ros2_ws_real
RUN_ID="fail_model_placeholder_$(date -u +%Y%m%d_%H%M%S)"
source tools/day05/common_env.sh; sanitize_env
EXEC="install/robot_orchestrator_v03/lib/robot_orchestrator_v03/regression_v03"
"$EXEC" --config tools/day05/config_v03.yaml --run-id "$RUN_ID" --policy model || true
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "failures/cases_v0.1/'"$CID"'/evidence/fail_metrics_report.json"

RUN_ID="pass_model_placeholder_rule_$(date -u +%Y%m%d_%H%M%S)"
"$EXEC" --config tools/day05/config_v03.yaml --run-id "$RUN_ID" --policy rule
cp "metrics/day05/${RUN_ID}/metrics_report_v03.json" "failures/cases_v0.1/'"$CID"'/evidence/pass_metrics_report.json"
EOT
chmod +x "${BASE}/${CID}/repro.sh"

echo "[OK] failures v0.1 skeleton created under ${BASE}"
echo "Next: run each repro.sh (requires bringup running)."
EOF
chmod +x "${WS}/tools/${DAY}/make_failures_v01.sh"

# ---- docs skeletons ----
if [[ ! -f "${WS}/docs/day05.md" ]]; then
cat > "${WS}/docs/day05.md" <<EOF
# Day05 (run_id: ${RUN_ID})

## Objective
- v0.3: metrics pipeline + failures v0.1 + policy slot

## Commands executed (paste terminal history)
- ...

## Results
- metrics: metrics/day05/${RUN_ID}/metrics_report_v03.json
- artifacts: artifacts/day05/${RUN_ID}/

## Pitfalls & Fixes
- ...

## Next
- ...
EOF
fi

# interface doc append (v0.3 semantics) - do NOT break old content
mkdir -p "${WS}/docs/interfaces"
if [[ ! -f "${WS}/docs/interfaces/v0.md" ]]; then
  cat > "${WS}/docs/interfaces/v0.md" <<'EOF'
# Interfaces v0
(legacy content placeholder)
EOF
fi

if ! grep -q "## v0.3 semantics" "${WS}/docs/interfaces/v0.md"; then
cat >> "${WS}/docs/interfaces/v0.md" <<'EOF'

## v0.3 semantics (Day05)

### Topics (frozen v0)
- /robot/state : sensor_msgs/JointState
- /robot/cmd   : trajectory_msgs/JointTrajectory
  - cmd rule: last point wins
  - joint alignment: match by joint_names if provided, else by order

### Skills (Action API)
- /robot/execute_skill : (custom action type resolved at runtime)
  - Goal: must contain skill identifier (string) + optional params (json string) if fields exist
  - Feedback: optional progress (implementation-defined)
  - Result: must expose success semantics via one of:
    - error_code == 0 (preferred) + reason string
    - OR success==true
  - Outcome mapping:
    - SUCCEEDED => skill success
    - ABORTED   => skill failed (server-side)
    - CANCELED  => skill canceled (client requested cancel accepted)
  - Timeout:
    - client-side goal/result wait timeout => treated as timeout error

### Error codes (normative)
- 0: OK
- 1: INVALID_SKILL
- 2: BAD_PARAMS
- 3: TIMEOUT
- 4: CANCELED
- 5: INTERNAL

### Policy slot (orchestrator responsibility)
- Policy decides: {skill_name, params_json}
- Orchestrator common layer enforces: rate limit, timeout, retry, fallback
- Policy must NOT touch joint-level details
EOF
fi

echo "[OK] Day05 scaffold generated."
echo "Next: build (tools/day05/build_ws_v03.sh), then run regression (tools/day05/run_regression_v03.sh rule)."
