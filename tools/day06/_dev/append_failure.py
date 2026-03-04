import json
import os
import sys
import time

def main():
    if len(sys.argv) != 8:
        print("Usage: append_failure.py <db_jsonl> <case_id> <run_id> <success> <responsibility> <error_code> <run_dir>")
        sys.exit(2)

    db, case_id, run_id, success_s, resp, ec, run_dir = sys.argv[1:]
    success = success_s.lower() in ("1", "true", "yes", "y")

    item = {
        "case_id": case_id,
        "run_id": run_id,
        "ts": time.time(),
        "success": success,
        "responsibility": resp,
        "error_code": ec,
        "summary": f"{'PASS' if success else 'FAIL'} {ec} ({resp})",
        "refs": {
            "trace": os.path.join(run_dir, "trace.jsonl"),
            "metrics": os.path.join(run_dir, "metrics_report_v04.json"),
            "evidence_dir": os.path.join(run_dir, "cases", case_id, "evidence"),
        }
    }

    os.makedirs(os.path.dirname(db), exist_ok=True)
    with open(db, "a", encoding="utf-8") as f:
        f.write(json.dumps(item, ensure_ascii=False, sort_keys=True) + "\n")

    print("[OK] appended case:", case_id)

if __name__ == "__main__":
    main()
