# Safety-audited VLA Integration Harness (ROS2 Humble) — v0.5

> Author: Richard37546  
> 目标：做一个**可复现**的机器人评测/回归工程骨架，把“机器人开发（ROS2）+ 多模态大模型（VLA/OpenVLA slot-in）+ 安全审计（Guardrails/FTA/RPN/ASR）”串成一条能跑、能复盘、能对比的证据链。

---

## 读者画像：适合谁？
- 你**从没做过机器人项目**，想快速建立 ROS2 工程直觉（workspace / topic / action / launch / bag / 回归）。
- 你对**多模态大模型在机器人里的落地**好奇，想看一个“RulePolicy vs ModelPolicy（OpenVLA）”的工程化插槽与对照评测方式。
- 你有**安全/可靠性**背景（或想补这一块），希望看到“可审计”的工程呈现，而不是只展示 demo。

> 项目作者（我）一开始也是从零起步：这套工程结构就是为“新手不迷路 + 复习不遗忘”设计的。

---

## 你能在这里学到什么（零基础友好）
- **ROS2 工程最小闭环**：节点、Topic、Action、launch、colcon、rosbag 的核心概念如何落地到一套可回归工程。
- **Policy Contract（契约化接口）**：Observation / Action / Trace 为什么要冻结、如何让系统变“可观测、可评测、可回放”。
- **评测与回归的工程方法**：一次运行如何产出 metrics、失败库、trace 列表，并能稳定复现。
- **VLA slot-in（OpenVLA 接入）**：同一套接口下 RulePolicy 与 ModelPolicy 如何对照评测，并支持自动回退。
- **安全审计产物**：Guardrails、FTA/RPN、ASR（对抗成功率）如何从“想法”变成 repo 内可复现、可验收的证据文件。

---

## What you get in 60 seconds（仓库里有什么）
- **Policy Contract v0**：可审计的 Observation/Action/Trace schema（docs 内有说明）
- **Regression harness**：Day8–Day10 一键脚本与评测入口（tools/）
- **Safety evidence**：failures、FTA/RPN、ASR summary（full 模式）、以及示例 evidence pack（examples/）
- **VLA slot-in**：RulePolicy vs ModelPolicy 的对照评测位（可选 full 模式）

---

## Repo layout（去哪里找什么）
- `src/`：ROS2 packages（核心代码）
- `tools/`：可复现脚本入口（Day8–Day10 为主）
- `metrics/`：KPI / ASR 等指标计算
- `failures/`：失败库 + schema（如何记录失败、如何复盘）
- `safety/`：FTA / RPN 等安全审计产物
- `docs/`：Day1–Day10 叙事文档 + Contract 说明
- `eval/`：evalset / manifest（评测用的输入列表）
- `examples/evidence_pack_v0.5/`：一份小型示例输出（让你知道“结果长什么样”）

---

## 学习路线（Day1–Day10 的“复盘地图”）
> 你可以把它当成“工程笔记目录”，每一天都能回放你当时做了什么、为什么这样做、产物是什么。

| Day | 你在学什么（直觉） | 关键产物（可验收） | 入口/文档 |
|---|---|---|---|
| Day1–Day2 | ROS2 最小闭环 + 工程结构不乱 | 能稳定发布/订阅、能跑最小 demo | `docs/`（叙事） |
| Day3–Day5 | 可观测/可回归（metrics/失败库/CI） | failures + metrics 基线 | `failures/`, `metrics/`, `tools/` |
| Day6 | Policy Contract v0（冻结语义） | trace 可回放、字段稳定 | `docs/policy_contract_v0.md` |
| Day7 | OpenVLA slot-in（推理接入） | ModelPolicy vs RulePolicy 对照位 | `tools/` |
| Day8–Day10 | v0.5 证据包（可复现） | evidence_pack + FTA/RPN + ASR（可选） | `tools/day10/` + `examples/` |

---

## Quickstart（core：不要求模型权重）
> Core 模式聚焦：bringup + RulePolicy + metrics + evidence pack 结构可跑。  
> ✅ 适合零基础先跑通全链路，建立信心与工程地图。

```bash
# TODO（后续会提供一条命令入口）
# ./tools/repro_v0.5_core.sh