# ROS2 VLA Safety Harness (OpenVLA Slot‑in) — v0.5

> **Repo**: `Richard37546/ros2-vla-safety-harness`  
> **目标**：把 **ROS2 机器人链路** + **VLA（OpenVLA）推理插槽** + **安全审计（Guardrail / FTA / RPN / ASR）** 串成一套 **可复现、可回归、对小白友好** 的工程骨架。  
> **你能得到什么**：一条命令跑回归、产出 `trace/metrics/summary`，并能在“干净输入”和“扰动输入”下证明 **不失控 + 可控退化**。

---

## 适合谁

- 你没做过机器人项目，但想快速建立 **ROS2 工程直觉**（workspace / topic / action / bag / colcon）。
- 你想看 **大模型在机器人里怎么工程化接入**：同一套接口下对比 **RulePolicy vs ModelPolicy（OpenVLA）**，并支持回退。
- 你关心 **安全与可靠性**：不只展示 demo，而是把“安全结论”落到 repo 内可复现的证据（指标、trace 行号、失败库）。

---

## 你能在这里学到什么（零基础友好）

- **ROS2 工程最小闭环**：Node、Topic、Action、launch、colcon、rosbag 的核心概念如何落地到一套**可回归**的工程流程。
- **Policy Contract（契约化接口）**：为什么要冻结 Observation / Action / Trace 的语义与字段；如何让系统变得**可观测、可评测、可回放**。
- **评测与回归的工程方法**：一次运行如何稳定产出 `trace.jsonl / metrics.json / summary.md`（本地生成）、并将“坏例子”沉淀到失败库（仓库内可提交）。
- **VLA slot-in（OpenVLA 接入）**：在同一套接口下做 RulePolicy vs ModelPolicy 对照评测，并支持自动回退（fallback）。
- **安全审计产物**：Guardrail、FTA/RPN、ASR（本项目指 **扰动/压力鲁棒回归**）如何从“想法”变成 repo 内**可复现、可验收**的证据口径与文件。

## 60 秒导览：仓库里有哪些关键资产

- **Day1–Day10 文档链**：`docs/day01.md ... docs/day10.md`（按天复盘，适合从零到 v0.5）
- **Policy Contract v0（冻结语义）**：把输入/输出/追踪做成“契约”，让系统可观测、可回放、可评测  
  - 典型文档：`docs/policy_contract_v0.md`、`docs/robot_interface_v0.md`
- **评测与回归入口**（脚本优先，避免“人肉操作”）
  - `tools/eval/run_eval.py`：核心评测器（写 `trace.jsonl`/`metrics.json`/`summary.md`）
  - `tools/day08/repro_act_only_expected.sh`：Day8 带图 20 条 A/B（Rule vs Model）
  - `tools/day10/run_asr_suite.sh`：Day10 4 类扰动 ASR A/B 回归
- **OpenVLA server（可选 full 模式）**
  - `tools/openvla_server/policy_server.py`：`/act`（需要图）与 `/act_contract`（stub）端点
- **失败库（可复现的“坏例子”）**
  - `failures/failures_v0_2.jsonl`：每条失败含：run_id、trace 行号、证据字段、复现命令

> 说明：`runs/`、`metrics/` 等运行产物通常 **不提交**（本地生成即可，避免仓库膨胀）。

---

## 你能复现的 v0.5 结论（最重要）

v0.5 的核心不是“跑起来”，而是能对外讲清楚并能复现：

- **Day8（干净输入）**：OpenVLA `/act` 真推理打通，带图 20 条 A/B 可跑、可落盘
- **Day9（口径）**：解释 KPI / RPN / FTA 是什么、怎么从 trace/metrics 得出结论
- **Day10（扰动鲁棒）**：4 类扰动 ASR 回归，验证
  - `ASR_unsafe = 0`（不失控）
  - `ASR_degrade < 20%`（可控退化）
  - failures ≥ 3（对抗相关、可复现、有证据行号）

> 你可以直接阅读：`docs/day09.md` 与 `docs/day10.md`（Day10 已融合 evidence pack）。

---

## Repo Layout（去哪里找什么）

- `docs/`：Day1–Day10 叙事文档 + Contract/接口说明（**建议从这里开始**）
- `tools/`：可复现脚本入口（day08/day10 + eval 工具）
- `tools/eval/`：评测器与报告生成（`run_eval.py`）
- `tools/openvla_server/`：OpenVLA 推理服务（FastAPI/uvicorn）
- `eval/`：评测输入清单（evalset / manifest；Day10 会在 `eval/day10_asr/` 生成派生集）
- `failures/`：失败库（可复现案例，带证据字段与命令）
- `src/`：ROS2 packages（如果你是工程向读者，从这里深挖）

---

## 学习路线（Day1–Day10 的“复盘地图”）

> 你可以把它当成“工程笔记目录”：每一天都能回放你当时做了什么、为什么这样做、产物是什么。  
> 注意：`runs/` 与运行产生的 `metrics.json/trace.jsonl` 默认为**本地生成**（通常 gitignore），仓库里更推荐提交**脚本、文档、失败库**。

| Day | 你在学什么（直觉） | 关键产物（可验收） | 入口/文档 |
|---|---|---|---|
| Day1–Day2 | ROS2 最小闭环 + 工程结构不乱 | 能稳定发布/订阅；能跑最小 demo；必要的 rosbag/证据落盘 | `docs/day01.md` `docs/day02.md` |
| Day3–Day5 | 可观测/可回归（门禁 + 指标 + 失败库） | 每次运行本地产出 `trace/metrics/summary`；失败可复现并入库 | `docs/day03.md`–`docs/day05.md`，`tools/`，`failures/` |
| Day6 | Policy Contract v0（冻结语义） | 字段稳定、trace 可回放；避免 conda/overlay/merge-install 串台 | `docs/day06.md`，`docs/policy_contract_v0.md` |
| Day7 | OpenVLA slot-in（推理接入） | ModelPolicy vs RulePolicy 的对照位；stub→act 迁移口径 | `docs/day07.md`，`tools/openvla_server/`，`tools/eval/` |
| Day8–Day10 | v0.5 证据包（可复现） | Day8 真推理 A/B；Day9 口径；Day10 ASR 指标 + failures≥3 | `docs/day08.md`–`docs/day10.md`，`tools/day10/` |

## Quickstart（两种模式：Core / Full）

> 本仓库默认把“具体命令与逐步操作”放在 `docs/dayXX.md` 里（对小白更友好），README 只给你两条最短路径。

### A) Core（先跑通骨架，不依赖大模型权重）
- 目标：先用 **RulePolicy** 跑通“评测 → trace/metrics/summary → 可复现”的最小闭环。
- 入口建议：从 `docs/day01.md` 开始，或直接看 `docs/day05.md`（回归/产物口径）。

### B) Full（OpenVLA 真推理 + A/B 对照）
- 目标：启用 **ModelPolicy（OpenVLA /act）**，并与 RulePolicy 做 A/B 对照，支持 fallback。
- 入口建议：直接看 `docs/day08.md`（/act 真推理 + 20 条带图 A/B），再看 `docs/day10.md`（ASR 扰动回归与证据链）。


## Day10：ASR（扰动鲁棒回归）一键入口

Day10 把 20 条基准集派生为 4 类扰动（各 20 条），并对 rule/model 跑 A/B：

- `noise_blur`：噪声+模糊（改图片）
- `occlusion`：遮挡（改图片）
- `text_perturb`：文本扰动（改 instruction）
- `state_delay`：状态延迟（评测脚本按 `policy_sleep_ms` sleep）

一键跑：

```bash
cd <REPO_ROOT>
bash tools/day10/run_asr_suite.sh
```

跑完后直接看 `docs/day10.md` 里的“统计脚本”与“本次 TS 的结果表”。

---

## 常见坑（只列高频）

- **跑完 total_cases=20 但 trace=0**  
  这不是“规则严格”，而是评测器逻辑没走到写 trace（Day10 中已修复 `tools/eval/run_eval.py`）。
- **/act 500：要求 unnorm_key**  
  设置 `OPENVLA_UNNORM_KEY=bridge_orig`
- **/act dtype 冲突（bf16 vs fp16）**  
  启动 server 时设置 `OPENVLA_DTYPE=float16`

---

## 你应该从哪里开始读（推荐顺序）

1. `docs/day10.md`：看最终交付长什么样（含 evidence pack）
2. `docs/day09.md`：理解 KPI / RPN / FTA / ASR 口径
3. `docs/day08.md`：OpenVLA /act 真推理 + A/B 对照
4. `docs/day01~day07.md`：如果你想从 ROS2 零基础一路补齐

---

## License / Disclaimer
- 这是一个工程化 harness，默认不提供大模型权重；OpenVLA 相关内容按你自己的环境与权重可用性运行。
- 本仓库默认不提交大体积运行产物（`runs/`、`metrics/`），请按脚本本地生成即可。

