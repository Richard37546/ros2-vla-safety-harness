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
