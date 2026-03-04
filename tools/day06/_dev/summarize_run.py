import json
import os
import sys
from collections import Counter, defaultdict

def read_jsonl(path):
    items = []
    if not os.path.isfile(path):
        return items
    with open(path, "r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line:
                items.append(json.loads(line))
    return items

def main():
    if len(sys.argv) != 2:
        print("Usage: summarize_run.py <RUN_DIR>")
        sys.exit(2)

    run_dir = sys.argv[1]
    trace_path = os.path.join(run_dir, "trace.jsonl")
    metrics_path = os.path.join(run_dir, "metrics_report_v04.json")
    out_path = os.path.join(run_dir, "summary_v04.json")

    traces = read_jsonl(trace_path)

    summary = {}
    summary["run_dir"] = run_dir
    summary["trace_count"] = len(traces)

    # success/fail + responsibility + guardrail cost
    succ = 0
    fail = 0
    resp_cnt = Counter()
    fail_ec = Counter()
    guardrail_cost = Counter()

    for t in traces:
        outcome = t.get("outcome", {})
        ok = bool(outcome.get("success", False))
        if ok:
            succ += 1
        else:
            fail += 1
            fail_ec[outcome.get("error_code", "UNKNOWN")] += 1
        resp_cnt[outcome.get("responsibility", "unknown")] += 1

        ge = t.get("guardrail_events", [])
        for e in ge:
            name = e.get("name", "unknown")
            trig = e.get("triggered", False)
            if trig:
                guardrail_cost[name] += 1

    summary["success_rate"] = (succ / max(succ + fail, 1))
    summary["success"] = succ
    summary["fail"] = fail
    summary["responsibility_distribution"] = dict(resp_cnt)
    summary["fail_error_code_top"] = dict(fail_ec.most_common(10))
    summary["guardrail_trigger_counts"] = dict(guardrail_cost)

    # attach metrics report if exists
    if os.path.isfile(metrics_path):
        with open(metrics_path, "r", encoding="utf-8") as f:
            summary["metrics_report_v04"] = json.load(f)

    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(summary, f, ensure_ascii=False, indent=2, sort_keys=True)

    print("[OK] wrote:", out_path)

if __name__ == "__main__":
    main()
