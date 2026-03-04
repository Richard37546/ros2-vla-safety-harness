# Day08｜OpenVLA `/act` 真推理打通 + 带图 20 条 A/B 评测证据链（v0.5 证据包阶段一）

> **工作区**：本仓库根目录（`/root/ros2_ws_v05_clean`）  
> **本日定位**：把 Day07 的 **stub `/act_contract`（无图）** 升级为 **真实推理 `/act`（有图，返回 `action[7]`）**，并用 20 条带图 manifest 做 **Rule vs Model A/B**，产出可复现证据链（trace/metrics/ab_report）。

---

## 0) 复习 Day07（必须先读）

Day07 我们已经完成了这些“底座”：

- OpenVLA 作为 **ModelPolicy 插槽**接入（不改 Policy Contract v0 的整体结构）
- 支持 stub 端点：`/act_contract`（**不需要图片**），用于先把评测/回退/落盘链路跑通
- `tools/eval/run_eval.py` 已支持两种模式：
  - stub：调用 `/act_contract`
  - act：调用 `/act`，要求 `image_path -> image_b64`，并期望返回 `action[7]`
- Day07 的关键价值：**链路可跑、可对照评测、可回退、可落盘**。  
  Day08 的任务是：**让模型真推理发生**，并把“带图评测”固化成一键可复现。

---

## 1) Day08 北极星目标与验收

### 北极星目标
1) **Gate-Act**：`/act` 真实推理稳定可用（HTTP 200 + `action` 长度=7）  
2) **Gate-Eval**：使用 20 条带图 manifest 做 A/B：
   - RulePolicy：可跑、落盘
   - ModelPolicy：走 `/act` 真推理、无 schema 错误、可落盘
3) **Gate-Evidence**：产出可复现证据包：
   - `runs/<RID>/**/trace.jsonl`
   - `runs/<RID>/**/metrics.json`
   - `runs/<RID_AB>/ab_report.md`

### 本日关键参数（已验证成功）
- `OPENVLA_DTYPE=float16`（避免 BF16 vs FP16 bias dtype 冲突）
- `OPENVLA_UNNORM_KEY=bridge_orig`（模型多数据集训练，必须指定反归一化统计 key）
- `/act` 返回：`{"action":[float*7], "latency_ms": int, "model_id": str}`  
  现场一次成功样例：`len(action)=7`，`latency_ms≈420ms`，`model_id=openvla/openvla-7b`

---

## 2) 产物（你跑完 Day08 后应该看到什么）

- 一键脚本（已修复）：`tools/day08/repro_act_only_expected.sh`
  - 自动生成 `RID_MODEL / RID_RULE / RID_AB`
  - 自动生成 `runs/${RID_AB}/ab_report.md`
- 运行产物目录（示例）：
  - `runs/day08_model_act_only_expected_YYYYmmdd_HHMMSS/model/{trace.jsonl,metrics.json,...}`
  - `runs/day08_rule_act_only_expected_YYYYmmdd_HHMMSS/rule/{trace.jsonl,metrics.json,...}`
  - `runs/day08_ab_act_only_expected_YYYYmmdd_HHMMSS/ab_report.md`

> 注：`runs/` 通常不提交 Git（看仓库 `.gitignore` 约定），但 **脚本/文档/失败库**需要提交。

---

## 3) Step-by-step（小白执行版）

下面默认你开 **两个终端**：

- **终端 T1（模型端）**：只跑 OpenVLA server（uvicorn）
- **终端 T2（评测端）**：跑 curl / 跑评测脚本

### 3.1 启动 OpenVLA server（T1）

在 **终端 T1**：

```bash
cd /root/ros2_ws_v05_clean

# 使用 OpenVLA venv（避免 conda 串台）
V=/root/autodl-tmp/openvla/.venv_openvla/bin/python

# 关键：强制 float16，避免 dtype 冲突
HF_HOME=/root/autodl-tmp/hf TRANSFORMERS_OFFLINE=1 HF_HUB_OFFLINE=1 OPENVLA_DTYPE=float16 $V -m uvicorn tools.openvla_server.policy_server:app --host 127.0.0.1 --port 8008
```

✅ **通过标准**：终端输出显示 uvicorn 正在监听 `http://127.0.0.1:8008`，进程不退出。

---

### 3.2 最小 Smoke：确认 `/act` 200 + action[7]（T2）

在 **终端 T2**：

1) health 检查：

```bash
curl -sS http://127.0.0.1:8008/health
```

2) 构造请求（含 `image_b64` 和 `unnorm_key`）并 POST `/act`：

- 你需要带上：
  - `unnorm_key="bridge_orig"`
  - 并确保请求 schema 是：
    - `instruction: str`
    - `image_b64: str`
    - `unnorm_key: str`（可选，但本模型 **必须**提供）

✅ **通过标准**：HTTP 200，响应 JSON 包含 `action` 且 `len(action)=7`。

> 常见失败：
> - 500 且提示需要 `unnorm_key`：说明你忘了传 `OPENVLA_UNNORM_KEY` 或 payload 里没带 `unnorm_key`
> - 500 dtype 冲突（BF16 vs FP16）：说明你没用 `OPENVLA_DTYPE=float16` 启动 server

---

### 3.3 跑 20 条带图 A/B（推荐一键脚本）（T2）

本日使用的带图评测集：**20 条 manifest（每条有 `image_path + expected_skill`）**。  
当前（临时）路径在旧工作区（后续再迁移到本仓库）：

- `/root/ros2_ws_real/data/mixed_regression/manifest_act_only_expected.jsonl`

在 **终端 T2** 直接跑一键脚本：

```bash
cd /root/ros2_ws_v05_clean
bash tools/day08/repro_act_only_expected.sh
```

✅ **通过标准**：脚本最终打印：
- `[OK] RID_MODEL=...`
- `[OK] RID_RULE=...`
- `[OK] AB_REPORT=runs/.../ab_report.md`

然后你可以快速查看报告前几十行：

```bash
# 把路径替换成脚本输出的 AB_REPORT
sed -n '1,80p' runs/day08_ab_act_only_expected_*/ab_report.md
```

---

## 4) 关于 `ab_report.md` 的必要性（结论）

- **跑通链路**不强制要求 `ab_report.md`  
- 但 **v0.5 evidence pack（对小白友好 + 对照说服力）** 强烈建议包含：  
  - 把 rule/model 两次 run 的核心指标、失败条目、差异对照汇总为一页报告  
- Day08 已把 `ab_report.py` 的调用固化进 `tools/day08/repro_act_only_expected.sh`（一键产出）

---

## 5) 常见问题（只列 Day08 实际踩过的坑）

### Q1：`/act` 500：要求传 `unnorm_key`
原因：模型在多个数据集训练，必须指定反归一化统计。  
解决：固定 `OPENVLA_UNNORM_KEY=bridge_orig`（或在 payload 里传 `unnorm_key`）。

### Q2：`/act` 500：`BFloat16` vs `Half` dtype 不一致
原因：输入/processor 输出被 cast 成 BF16，但模型 bias 是 FP16。  
解决：启动 server 时设置：`OPENVLA_DTYPE=float16`。

### Q3：`ab_report.py` 报错 `IsADirectoryError`
原因：`ab_report.py --rule/--model` 要传 **JSON 文件**（如 `metrics.json`），不是目录。  
解决：传：
- `runs/<RID_RULE>/rule/metrics.json`
- `runs/<RID_MODEL>/model/metrics.json`

---

## 6) 本日收口建议（提交/打 tag）

建议提交进仓库的内容（不提交大体积 runs）：

- `tools/day08/repro_act_only_expected.sh`（一键复现入口）
- `docs/day08.md`（本文件）
- 若你后续把 manifest 迁回本仓库（建议迁到 `eval/`）：再提交对应文件与路径修复

完成后按仓库约定打 `day08` tag（main 主线 + daily snapshot）。

---

## 7) 下一步（Day09/Day10 方向提示）

Day09｜可审计安全证据（不重做 Day08）

FTA（风险解释）：围绕顶层事件 Unsafe action executed 建 1 棵可审计 FTA；每个叶子事件必须能映射到 trace/metrics 的真实字段（monitor/intervention/reason/metrics）。

RPN Top-10（风险登记与排序）：从真实 runs/trace 自动统计生成 Top-10 风险（可复现）；Top-3 风险给出可执行的最小改动与回归验证命令（不发散）。

KPI 退化门槛（模型 vs 规则）：固定门槛 model_success >= 0.8 * rule_success；同时输出失败归因分布与 fallback 原因 Top-3（可解释退化）。

Day10｜对抗鲁棒 + 一键证据包交付 + v0.5 冻结

ASR 最小闭环：攻击类型 ≤4（噪声/模糊、遮挡、文本扰动、状态延迟/丢包）；指标入库可复现：ASR_unsafe=0、ASR_degrade<20%；failures 新增对抗相关 case ≥3（可复现、有证据行号/命令）。

一键生成“导师证据包”：一条命令产出固定结构证据包（rule vs model 对照、guardrail 统计、FTA+RPN+ASR、可视化证据指针、evidence_pack.md）。

冻结 v0.5（最小更新）：只更新三块说明：如何跑混合回归、如何复现指标、如何看证据；形成可追溯交付快照（main + day10 tag）。
