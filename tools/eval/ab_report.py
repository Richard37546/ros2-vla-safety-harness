#!/usr/bin/env python3
import argparse, json, os, time
from collections import Counter

def load_json(path: str):
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)

def iter_jsonl(path: str):
    with open(path, "r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line:
                yield json.loads(line)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--run_id", required=True)
    ap.add_argument("--rule", required=True)
    ap.add_argument("--model", required=True)
    ap.add_argument("--trace_rule", required=True)
    ap.add_argument("--trace_model", required=True)
    ap.add_argument("--failures_out", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    rule = load_json(args.rule)
    model = load_json(args.model)

    # 统计 model 侧失败类型
    fail_reason = Counter()
    fallback_reason = Counter()
    exec_reason = Counter()

    model_traces = list(iter_jsonl(args.trace_model))
    for t in model_traces:
        if t.get("fallback"):
            fallback_reason[t.get("fallback_reason", "unknown")] += 1
        if not t.get("guardrail_ok", True):
            fail_reason[t.get("guardrail_reason", "unknown")] += 1
        if not t.get("exec_success", False):
            exec_reason[t.get("exec_reason", "unknown")] += 1

    os.makedirs(os.path.dirname(args.out), exist_ok=True)

    def fmt_metric(m):
        return {
            "success_rate": round(m.get("success_rate", 0.0), 4),
            "fallback_rate": round(m.get("fallback_rate", 0.0), 4),
            "avg_total_latency_ms": round(m.get("avg_total_latency_ms", 0.0), 2),
            "invalid_rate": round(m.get("invalid_rate", 0.0), 4),
            "model_err_cnt": m.get("model_err_cnt", 0),
            "total_cases": m.get("total_cases", 0),
        }

    with open(args.out, "w", encoding="utf-8") as f:
        f.write(f"# AB Report (run_id={args.run_id})\n\n")
        f.write("## Rule metrics\n\n```json\n")
        f.write(json.dumps(fmt_metric(rule), ensure_ascii=False, indent=2))
        f.write("\n```\n\n")
        f.write("## Model metrics\n\n```json\n")
        f.write(json.dumps(fmt_metric(model), ensure_ascii=False, indent=2))
        f.write("\n```\n\n")
        f.write("## Model fallback reasons (top)\n\n")
        for k, v in fallback_reason.most_common(10):
            f.write(f"- {k}: {v}\n")
        f.write("\n## Model exec failure reasons (top)\n\n")
        for k, v in exec_reason.most_common(10):
            f.write(f"- {k}: {v}\n")

    # 写 failures（抽样写 5 条：fallback 或 exec_fail）
    os.makedirs(os.path.dirname(args.failures_out), exist_ok=True)
    appended = 0
    with open(args.failures_out, "a", encoding="utf-8") as ffail:
        for t in model_traces:
            if appended >= 5:
                break
            if t.get("fallback") or (not t.get("exec_success", False)):
                rec = {
                    "ts_ms": int(time.time() * 1000),
                    "run_id": args.run_id,
                    "case_id": t.get("case_id"),
                    "phase": "policy_or_execution",
                    "blame": "policy/model" if t.get("fallback") else "execution",
                    "reason": t.get("fallback_reason") or t.get("exec_reason"),
                    "evidence": {
                        "trace_model": args.trace_model,
                        "ab_report": args.out,
                    },
                }
                ffail.write(json.dumps(rec, ensure_ascii=False) + "\n")
                appended += 1

    print(f"wrote report -> {args.out}, appended_failures={appended}")

if __name__ == "__main__":
    main()
