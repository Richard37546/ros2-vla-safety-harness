import json
import os
import time
from pathlib import Path

import rclpy
import yaml

from .skill_client import SkillClient, RateLimiter

def main():
    ws = os.environ.get("WS")
    if not ws:
        # .../src/hand_orchestrator/hand_orchestrator/demo.py -> parents[4] is repo root
        ws = str(Path(__file__).resolve().parents[4])
    ws = str(Path(ws).resolve())
    run_id = (os.environ.get("RUN_ID") or "").strip().strip("\"'") or time.strftime("%Y%m%d_%H%M%S")
    outdir = Path(ws) / "metrics" / "day04" / run_id
    outdir.mkdir(parents=True, exist_ok=True)

    cfg_path = Path(ws) / "src" / "hand_orchestrator" / "config" / "orchestrator.yaml"
    cfg = yaml.safe_load(open(cfg_path, "r", encoding="utf-8"))
    rate_hz = float(cfg.get("rate_limit_hz", 2.0))
    default_timeout = float(cfg.get("default_timeout_sec", 2.0))
    max_retries = int(cfg.get("max_retries", 1))
    backoff = float(cfg.get("retry_backoff_sec", 0.3))
    fallback = str(cfg.get("fallback_skill", "hold"))

    rclpy.init()
    node = SkillClient("/robot/execute_skill")
    limiter = RateLimiter(rate_hz)

    report = {
        "run_id": run_id,
        "action": "/robot/execute_skill",
        "server_reachable": node.wait_server(timeout_sec=1.0),
        "calls": [],
        "ts_start": time.time(),
    }

    def guarded_call(skill_name: str, timeout_sec: float):
        limiter.wait()
        t0 = time.time()
        ok, code, msg, detail = node.call_skill(skill_name, timeout_sec=timeout_sec)
        return {
            "skill": skill_name, "ok": ok, "error_code": code, "error_msg": msg,
            "detail_json": detail, "latency_sec": time.time() - t0
        }

    rec = guarded_call("hold", default_timeout)
    report["calls"].append(rec)

    if not rec["ok"] and max_retries > 0:
        time.sleep(backoff)
        rec2 = guarded_call("hold", default_timeout)
        rec2["note"] = "retry"
        report["calls"].append(rec2)
        rec = rec2

    if not rec["ok"] and fallback and fallback != "hold":
        fb = guarded_call(fallback, default_timeout)
        fb["note"] = "fallback"
        report["calls"].append(fb)

    report["ts_end"] = time.time()
    report_path = outdir / "step6_metrics_report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")

    if not any(c["ok"] for c in report["calls"]):
        fail_dir = Path(ws) / "failures" / f"day04_step6_{run_id}"
        fail_dir.mkdir(parents=True, exist_ok=True)
        (fail_dir / "README.md").write_text(
            f"""# Failure Case (Day4 Step6) {run_id}

## Repro
1. Ensure server is running: /robot/execute_skill
2. Run: orchestrator_demo

## Expected
- Receive structured result from action server within timeout.

## Actual
- All calls failed (see metrics report).

## Evidence
- metrics: {report_path}
- last call: {report["calls"][-1]}

## Suspected Root Cause
- Server not running / action not available / timeout too small.

## Fix
- (fill after debug)

## Regression
- (fill after rerun)
""",
            encoding="utf-8"
        )

    print(f"[DONE] wrote {report_path}")
    rclpy.shutdown()

if __name__ == "__main__":
    main()
