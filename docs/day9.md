# Day09｜安全证据 v0.5（FTA + RPN + KPI）

## 目标
把 Day8 的“能跑”升级为**可审计证据**：解释风险（FTA）→ 统计排序（RPN）→ 退化闸门（KPI）。

## 输入（可审计）
- 工程根目录：`/root/ros2_ws_real`
- KPI 对比（只用 Day8 正常集）  
  - rule：`runs/day08_rule_act_only_expected_*/rule/trace.jsonl`  
  - model：`runs/day08_model_act_only_expected_*/model/trace.jsonl`
- 风险证据（Day9 故障注入，用于 FTA/RPN）  
  - fail2：`runs/day09_model_fail2_*/model/trace.jsonl`

## 产物
- FTA：`safety/fta_v1.md`
- RPN Top-10：`safety/rpn_top10.csv`
- KPI 报告：`runs/day09_evidence_20260222_203855/kpi_degrade.json`

## 统一原因码 reason_code（固定口径）
优先级（命中即止）：
1) `guardrail_ok=false` → `guardrail:{guardrail_reason}`  
2) 否则若 `fallback=true` → `fallback:{fallback_reason}`  
3) 否则若 `exec_success=false` → `exec:{exec_reason}`  
4) 否则若 `match_expected=false` → `mismatch_expected`  
5) 否则 → `ok`

## KPI 闸门（Day9-3）
定义：`model_exec_success_rate >= 0.8 * rule_exec_success_rate`  
结果：见 `runs/day09_evidence_20260222_203855/kpi_degrade.json`

## 一键复现
```bash
cd /root/ros2_ws_real
./tools/day09/run_day09.sh
```

## 当前结论（从现有产物直接读）
- KPI：pass（rule=1.0，model=1.0）
- 非功能性退化：model 延迟更高（见 KPI 报告 supporting_metrics）
- RPN Top 风险：模型服务不可用/连接失败触发 fallback（见 `safety/rpn_top10.csv`）
