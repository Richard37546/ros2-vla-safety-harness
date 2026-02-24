# Day10 导师证据包（v0.5）

> 一条命令生成：`./tools/day10/build_evidence_pack.sh`  
> 证据包目录：`artifacts/day10_evidence_pack_20260223_114551`

## 1) 结论速览（2分钟）
- Day9 KPI（退化<20%）：见 `outputs/kpi_degrade.json`（pass=true）
- Day9 风险解释：FTA `outputs/fta_v1.md`；RPN Top-10 `outputs/rpn_top10.csv`
- Day10 ASR（对抗/扰动鲁棒）：`outputs/asr_summary.json`
  - 关注：ASR_unsafe（目标=0）、ASR_degrade（目标<20%）
- Failures（可复现）：`outputs/day10_asr_cases.md`

## 2) 可复现入口
```bash
cd /root/ros2_ws_real
./tools/day10/build_evidence_pack.sh
```

## 3) 关键文件清单（审计指针）
- Day9（安全证据）
  - FTA：`outputs/fta_v1.md`
  - RPN：`outputs/rpn_top10.csv`
  - KPI：`outputs/kpi_degrade.json`
  - Day9 文档：`outputs/day9.md`
- Day10（ASR 对抗/扰动）
  - ASR 指标：`outputs/asr_summary.json`
  - guardrail/fallback 汇总：`outputs/guardrail_fallback_summary.json`
  - 对抗 failures：`outputs/day10_asr_cases.md`
  - 运行清单：`inputs/day10_asr_runs.txt`

## 4) RViz/可视化证据
- 本次为离线回归（act_only_expected / ASR mini5）。若有 RViz 截图或 rosbag，请放入 `visuals/` 并在此列出文件名；否则标记 N/A。
- 当前：N/A

