# v0.5 冻结快照（Day10）

## 本次冻结对应的证据包
- evidence_pack：`artifacts/day10_evidence_pack_20260223_114551/evidence_pack.md`
- 关键输出目录：`artifacts/day10_evidence_pack_20260223_114551/outputs/`

## 一键复现（重新生成新的证据包目录）
```bash
cd /root/ros2_ws_real
./tools/day10/build_evidence_pack.sh
```

## 核心结论（直接以证据文件为准）
- Day9 KPI（退化<20%）：见 `outputs/kpi_degrade.json`（pass=true）
- Day9 风险解释：`outputs/fta_v1.md` + `outputs/rpn_top10.csv`
- Day10 ASR（对抗/扰动鲁棒）：`outputs/asr_summary.json`
  - 关注：ASR_unsafe（目标=0），ASR_degrade（目标<20%）
- Failures（可复现）：`outputs/day10_asr_cases.md`

## 备注
- 本冻结为“文档快照冻结”（未做 git tag/commit）。所有结论以 evidence_pack 内文件内容为准。
