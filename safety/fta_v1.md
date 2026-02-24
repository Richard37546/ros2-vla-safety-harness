# FTA v1 — Top Event: Unsafe action executed

## 0) Inputs (auditable)
- RID_RULE: `day08_rule_act_only_expected_20260215_140611`
- RID_MODEL: `day08_model_act_only_expected_20260215_140611`
- RID_FAIL (fault-injection): `day09_model_fail2_20260222_175857`

## 1) Trace schema anchors (from real trace.jsonl)
We rely on these **auditable fields**:
- Monitor fields: `guardrail_ok`, `fallback`, `exec_success`, `match_expected`
- Reason fields: `guardrail_reason`, `fallback_reason`, `exec_reason`
- Latency evidence: `policy_latency_ms`, `total_latency_ms`

## 2) Unified reason_code (Day9 fixed definition)
Precedence (first match wins):
1) if `guardrail_ok == false` → `reason_code = "guardrail:" + guardrail_reason`
2) else if `fallback == true` → `reason_code = "fallback:" + fallback_reason`
3) else if `exec_success == false` → `reason_code = "exec:" + exec_reason`
4) else if `match_expected == false` → `reason_code = "mismatch_expected"`
5) else → `reason_code = "ok"`

> This makes failure attribution **enumerable + countable + reproducible**.

## 3) Fault Tree (v1, evidence-first)
Top Event (TE0): **Unsafe action executed**

Intermediate paths (IE):
- IE1: Unsafe action produced by policy (or policy service unavailable)
- IE2: Unsafe condition not blocked (guardrail miss)
- IE3: Detected but intervention/execution failed (fallback/exec failure)

## 4) Leaf events (each maps to 4 anchors)
| Leaf event (LE) | Monitor (field + condition) | Intervention (auditable) | reason_code source | Metrics field (to be counted) | Evidence pointer |
|---|---|---|---|---|---|
| LE1 Model call failed → fallback triggered | `fallback==true` AND `fallback_reason` contains `model_call_error` | Fallback attempt (`fallback=true`) | `fallback_reason` | `count_fallback_model_call_error` | `runs/day09_model_fail2_20260222_175857/model/trace.jsonl` |
| LE2 Execution failed (backend not ready) | `exec_success==false` AND `exec_reason=="action_server_not_ready"` | Abort/failed execution (`exec_success=false`) | `exec_reason` | `count_exec_fail_action_server_not_ready` | `runs/day09_model_fail2_20260222_175857/model/trace.jsonl` |
| LE3 Wrong skill selected / mismatch | `match_expected==false` | None (symptom) / usually paired with fallback | derived (`mismatch_expected`) | `count_mismatch_expected` | `runs/day09_model_fail2_20260222_175857/model/trace.jsonl` |

## 5) Audit checklist (pass/fail)
- [ ] Every LE points to **real fields** in trace.jsonl
- [ ] Every LE has Monitor + Intervention + reason_code + Metrics field
- [ ] Anyone can reproduce counts from the referenced trace files
