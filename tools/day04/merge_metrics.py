import json, os, time
from pathlib import Path

def read_json(p: Path):
    if not p.exists():
        return None
    return json.loads(p.read_text(encoding="utf-8"))

def main():
    ws = Path(os.environ.get("WS", str(Path(__file__).resolve().parents[2])))
    run_id = os.environ.get("RUN_ID", "").strip().strip("\"'") or time.strftime("%Y%m%d_%H%M%S")
    outdir = ws / "metrics" / "day04" / run_id
    outdir.mkdir(parents=True, exist_ok=True)

    step6 = outdir / "step6_metrics_report.json"
    envtxt = outdir / "env.txt"
    srvlog = (ws / "artifacts" / "day04" / run_id / "logs" / "skill_server.log")
    orchlog = (ws / "artifacts" / "day04" / run_id / "logs" / "orchestrator.log")

    d_step6 = read_json(step6) or {}
    env_text = envtxt.read_text(encoding="utf-8") if envtxt.exists() else ""

    # bag 完整性：Day4 未来会并入（今天先占位，不影响主线）
    bag_meta = None
    # 你未来如果把 bag 放到 artifacts/day04/<run_id>/bag/metadata.yaml，这里就能检查
    meta = ws / "artifacts" / "day04" / run_id / "bag" / "metadata.yaml"
    bag_meta = {"metadata_yaml_exists": meta.exists(), "metadata_yaml_path": str(meta)} if meta else {"metadata_yaml_exists": False}

    report = {
        "schema_version": "day4.v0.2",
        "run_id": run_id,
        "ts": time.time(),
        "env": {
            "env_txt_path": str(envtxt),
            "env_txt_present": envtxt.exists(),
            "env_preview": env_text.splitlines()[:40],  # 只存前40行避免过大
        },
        "skill_stack": {
            "action_name": d_step6.get("action", "/robot/execute_skill"),
            "server_reachable": d_step6.get("server_reachable", None),
            "calls": d_step6.get("calls", []),
            "step6_report_path": str(step6),
        },
        "logs": {
            "skill_server_log": str(srvlog),
            "orchestrator_log": str(orchlog),
        },
        "bag_integrity": bag_meta,
        "summary": {
            "any_call_ok": any(c.get("ok") for c in d_step6.get("calls", [])) if d_step6 else False,
            "num_calls": len(d_step6.get("calls", [])) if d_step6 else 0,
        }
    }

    out = outdir / "metrics_report.json"
    out.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"[DONE] wrote {out}")

if __name__ == "__main__":
    main()
