# Day07｜OpenVLA 插槽接入（Gate2）｜stub/act 双模式｜A/B 对照｜可解释回退｜证据落盘

> 面向对象：第一次跑通本仓库 Day7 的读者（小白优先）。  
> 约定工作区：`/root/ros2_ws_v05_clean`。  
> 原则：**不改 Policy Contract v0**，只在“调用方式/脚本工程化/落盘证据链”上做增量。

---

## 0) 复习前一日（Day06 回顾）

Day06 已经把链路工程化成一条命令，并落盘 v0.4 证据包：

- `./hand_run day06_full`：build（`--merge-install`）→ bringup → gate → 契约回归 → 落盘 → auto-down
- 产物：`metrics/day06/<RUN_ID>/{trace.jsonl,metrics_report_v04.json,summary_v04.json}`
- 失败库：`failures/failures_v0_2.jsonl`（≥10，带归因字段）

Day07 在此基础上接入 OpenVLA，但仍要求：**可复现 + 可对照 + 可回退 + 可追溯**。

---

## 1) Day07 目标与验收口径（Gate2）

### 1.1 目标（一句话）
将 **OpenVLA** 作为 **ModelPolicy 插槽**接入现有评测链路，在不改契约的前提下交付：

- 可调用（model 可被评测脚本调用）
- 可对照评测（同一 evalset 下 rule vs model）
- 可回退（模型异常/非法/超时 → fallback rule，且记录原因）
- 可追溯（trace/metrics/summary + failures 落盘）
- 可一键（`./hand_day07` 或 `./hand_run day07_full`，含 lock 防复发）

### 1.2 最小验收（跑完必须看到）
- `runs/<RUN_ID>/ab_report.md` 存在（A/B 报告）
- 对应 run 有 trace/metrics/summary（名称以实现为准）
- failures 追加（jsonl 里能看到本次 run_id 与 refs）

---

## 2) stub / act 两种模式（先理解再跑）

Day07 存在两种模式。**模式不是“模型版本”，而是“端点 + 输入数据形态”的组合。**

### 2.1 stub（Day07 推荐：不需要图片）
- 端点：`/act_contract`
- 输入：`instruction + obs`（obs 来自 `/robot/state`）
- 不需要：`image_path`
- 目的：先把“模型插槽 + A/B + 回退 + 落盘”跑稳（Gate2）

### 2.2 act（Day08 使用：需要图片）
- 端点：`/act`
- 输入：必须包含图像（典型流程：`image_path -> base64 -> /act schema`）
- 目的：真正发生 OpenVLA 推理并返回标准 action（Day8 会先把 /act 跑稳）

---

## 3) OpenVLA 模型服务启动（Day07 核心之一）

### 3.1 模型来源
- Hugging Face：`openvla/openvla-7b`

### 3.2 启动命令（独立 venv + 独立 server，避免污染 ROS2）
> venv 固定：`/root/autodl-tmp/openvla/.venv_openvla`  
> server：`tools.openvla_server.policy_server:app`  
> 端口：`8008`

```bash
cd /root/ros2_ws_v05_clean
V=/root/autodl-tmp/openvla/.venv_openvla/bin/python

HF_HOME=/root/autodl-tmp/hf TRANSFORMERS_OFFLINE=1 HF_HUB_OFFLINE=1 $V -m uvicorn tools.openvla_server.policy_server:app --host 127.0.0.1 --port 8008
```

### 3.3 smoke test（Day07 必须测 /act_contract 的 POST）
```bash
curl -sS http://127.0.0.1:8008/health

curl -sS -X POST http://127.0.0.1:8008/act_contract   -H "Content-Type: application/json"   -d '{"instruction":"hold","obs":{"t":0,"joint_names":[],"pos":[],"vel":[],"eff":[]}}'
```

> 说明：只看 `/health` 不够；Day7 的“可用”标准是 **POST /act_contract 返回 200**。

---

## 4) 一键运行（推荐入口）

### 4.1 推荐入口
- `./hand_day07`

通常会做：清环境 / 清 stale lock / 调用 `day07_full` / 打印最新 report。

### 4.2 次优入口
- `./hand_run day07_full`

> 若遇到 lock：删除 `artifacts/day07/day07_full.lock`（路径以实现为准）再重跑。

---

## 5) Day07 相关脚本速览（简单但够用）

### 5.1 模型侧
- `tools/openvla_server/policy_server.py`：OpenVLA server（FastAPI/uvicorn），提供 `/health`、`/act_contract`、`/act`

### 5.2 数据与评测侧
- `tools/eval/capture_evalset.py`：从 `/robot/state` 抓取 obs 并生成 evalset（Day7 的 evalset 通常不含 image）
- `tools/eval/run_eval.py`：评测执行器（rule/model）
  - stub：调用 `/act_contract`
  - act：调用 `/act`（需要 image）
- `tools/eval/ab_report.py`：汇总 rule vs model → `runs/<RUN_ID>/ab_report.md`

### 5.3 调度侧
- `hand_py`：强制使用系统 `/usr/bin/python3` 并 source ROS 环境（用于避免 conda 抢 rclpy/ros2cli）
- `hand_day07`：wrapper（防复发入口）
- `hand_run`：包含 `day07_full` 主流水线（含 lock）

---

## 6) 本日关键坑与修复（只写真实会复发的）

### 6.1 “明明想跑 stub，却总报 image_path 缺失”
根因通常是：评测脚本在 model 分支按 `/act` 的规则运行（/act 要求 image）。  
修复口径：stub 必须走 `/act_contract`；`run_eval.py` 需支持 contract 分支。

### 6.2 为什么 smoke 必须 POST 对应端点
`/health` 200 只能说明服务活着；实际动作端点仍可能 422/500/timeout。  
因此：
- Day07 stub：smoke POST `/act_contract`
- Day08 act：smoke POST `/act`

---

## 7) 产物与验收

最小验收（stub 下不应出现 /act 的 image_path 错误）：

```bash
# 1) 找最新报告
find runs -maxdepth 3 -name ab_report.md | sort | tail -n 3

# 2) stub 下：model 不应再报 image_path required for /act
grep -RIn "missing image_path|required for /act" runs -n | tail -n 20 || true
```

---

## 8) Day08 预告（对齐 Day8 总结）

Day08 将把 OpenVLA `/act` 跑稳，并让评测脚本按 `/act` 标准发送图像请求：

- /act 200 且返回 action[7]（真实推理发生）
- 解决：trust_remote_code 交互、dtype 混用 500、输出 shape 不对等
- eval 适配：`image_path -> base64 -> /act schema`，并记录 raw_action/latency/fallback_reason
- 先跑 `act_only_expected`（20 条都有 image_path + expected_skill）作为最小闭环
- 固化一键入口与 docs/day08.md 避坑清单
