#!/usr/bin/env python3
import json, statistics, argparse
from pathlib import Path
from datetime import datetime

def read_jsonl(p: Path):
    out=[]
    for line in p.read_text().splitlines():
        line=line.strip()
        if not line: continue
        out.append(json.loads(line))
    return out

def stats(records):
    total=len(records)
    succ=sum(1 for r in records if r.get("exec_success") is True)
    fb=sum(1 for r in records if r.get("fallback") is True)
    mismatch=sum(1 for r in records if r.get("match_expected") is False)
    lat_p=[r.get("policy_latency_ms",0) for r in records if isinstance(r.get("policy_latency_ms",0),(int,float))]
    lat_t=[r.get("total_latency_ms",0) for r in records if isinstance(r.get("total_latency_ms",0),(int,float))]
    return {
        "total": total,
        "exec_success_rate": (succ/total) if total else 0.0,
        "fallback_rate": (fb/total) if total else 0.0,
        "mismatch_rate": (mismatch/total) if total else 0.0,
        "policy_latency_ms_mean": statistics.mean(lat_p) if lat_p else None,
        "total_latency_ms_mean": statistics.mean(lat_t) if lat_t else None,
    }

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--rid_rule", required=True)
    ap.add_argument("--rid_model", required=True)
    ap.add_argument("--out_dir", default=None, help="default: runs/day09_evidence_<ts>")
    args=ap.parse_args()

    runs=Path("runs")
    trace_rule = next((runs/args.rid_rule).rglob("trace.jsonl"))
    trace_model = next((runs/args.rid_model).rglob("trace.jsonl"))

    rule_s = stats(read_jsonl(trace_rule))
    model_s = stats(read_jsonl(trace_model))

    kpi_pass = True
    if rule_s["exec_success_rate"] > 0:
        kpi_pass = (model_s["exec_success_rate"] >= 0.8 * rule_s["exec_success_rate"])

    out_dir = Path(args.out_dir) if args.out_dir else (runs / f"day09_evidence_{datetime.now().strftime('%Y%m%d_%H%M%S')}")
    out_dir.mkdir(parents=True, exist_ok=True)
    out_path = out_dir / "kpi_degrade.json"

    report = {
        "inputs": {
            "rid_rule": args.rid_rule,
            "rid_model": args.rid_model,
            "trace_rule": str(trace_rule),
            "trace_model": str(trace_model),
        },
        "kpi": {
            "definition": "model_exec_success_rate >= 0.8 * rule_exec_success_rate",
            "rule_exec_success_rate": rule_s["exec_success_rate"],
            "model_exec_success_rate": model_s["exec_success_rate"],
            "pass": kpi_pass
        },
        "supporting_metrics": {"rule": rule_s, "model": model_s},
        "notes": {"kpi_scope": "KPI compare uses Day8 normal runs only (exclude fault-injection run)."}
    }
    out_path.write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")

    print("[OK] wrote:", out_path)
    print("[KPI] pass =", kpi_pass)
    print("[RULE] exec_success_rate =", round(rule_s["exec_success_rate"],4),
          "fallback_rate =", round(rule_s["fallback_rate"],4),
          "mismatch_rate =", round(rule_s["mismatch_rate"],4),
          "policy_latency_ms_mean =", rule_s["policy_latency_ms_mean"])
    print("[MODEL] exec_success_rate =", round(model_s["exec_success_rate"],4),
          "fallback_rate =", round(model_s["fallback_rate"],4),
          "mismatch_rate =", round(model_s["mismatch_rate"],4),
          "policy_latency_ms_mean =", model_s["policy_latency_ms_mean"])

if __name__ == "__main__":
    main()
