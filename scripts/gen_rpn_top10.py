#!/usr/bin/env python3
import json, csv, argparse
from pathlib import Path

def primary_reason_code(r: dict) -> str:
    # Day9 fixed precedence (first match wins)
    if r.get("guardrail_ok") is False:
        return "guardrail:" + str(r.get("guardrail_reason", "unknown"))
    if r.get("fallback") is True:
        return "fallback:" + str(r.get("fallback_reason", "unknown"))
    if r.get("exec_success") is False:
        return "exec:" + str(r.get("exec_reason", "unknown"))
    if r.get("match_expected") is False:
        return "mismatch_expected"
    return "ok"

def severity(rc: str) -> int:
    if rc.startswith("exec:"): return 4
    if rc.startswith("guardrail:"): return 4
    if rc.startswith("fallback:"): return 3
    if rc == "mismatch_expected": return 2
    return 1

def detectability(rc: str) -> int:
    if rc.startswith("guardrail:") or rc.startswith("fallback:"): return 1
    if rc.startswith("exec:"): return 2
    if rc == "mismatch_expected": return 3
    return 1

def occurrence_rating(freq: float) -> int:
    if freq < 0.01: return 1
    if freq < 0.05: return 2
    if freq < 0.20: return 3
    if freq < 0.50: return 4
    return 5

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--trace_list", required=True, help="file with trace.jsonl paths")
    ap.add_argument("--out_csv", default="safety/rpn_top10.csv")
    ap.add_argument("--topn", type=int, default=10)
    args=ap.parse_args()

    paths=[Path(p.strip()) for p in Path(args.trace_list).read_text().splitlines() if p.strip()]
    total_lines=0
    counts={}
    example={}

    for p in paths:
        with p.open("r",encoding="utf-8") as f:
            for line in f:
                line=line.strip()
                if not line: continue
                r=json.loads(line)
                total_lines += 1
                rc = primary_reason_code(r)
                if rc == "ok":
                    continue
                counts[rc] = counts.get(rc,0) + 1
                if rc not in example:
                    example[rc] = (r.get("run_id",""), r.get("policy",""), r.get("case_id",""), str(p))

    rows=[]
    for rc, c in sorted(counts.items(), key=lambda x: (-x[1], x[0])):
        freq = (c/total_lines) if total_lines else 0.0
        O=occurrence_rating(freq); S=severity(rc); D=detectability(rc)
        run_id, policy, case_id, trace_path = example[rc]
        rows.append({
            "reason_code": rc,
            "count": c,
            "freq_over_all_steps": round(freq, 6),
            "O": O, "S": S, "D": D,
            "RPN": O*S*D,
            "example_run_id": run_id,
            "example_policy": policy,
            "example_case_id": case_id,
            "example_trace": trace_path
        })

    rows.sort(key=lambda r: (-r["RPN"], -r["count"], r["reason_code"]))
    top = rows[:args.topn]

    out_path = Path(args.out_csv); out_path.parent.mkdir(parents=True, exist_ok=True)
    with out_path.open("w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(top[0].keys()) if top else ["reason_code"])
        w.writeheader()
        for r in top:
            w.writerow(r)

    print("[OK] traces =", len(paths), "total_lines =", total_lines, "non_ok_types =", len(counts))
    print("[OK] wrote", out_path)

if __name__ == "__main__":
    main()
