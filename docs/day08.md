# Day 08 — OpenVLA 真推理接入闭环（v0.5 证据包：可控/可解释退化/可回归）

> 北极星对齐：把 Day7 的“OpenVLA 可跑 + 对照评测 + 可回退”推进到 **“真实推理能稳定跑通 + 产出可复现证据（trace/metrics/report）+ 失败原因可解释并固化为闸门”**。  
> 本日不做训练/微调/换模型；只做工程闭环与可回归证据。

---

## 0. 产出物（Deliverables）

本日最终应在仓库中留下这些可复现证据（路径以本仓为准）：

1) **OpenVLA 推理服务可稳定启动**（/health 可访问，/act 能返回 action[7]）  
- 服务日志：`/tmp/openvla_policy_server.log`
- 健康检查：`curl http://127.0.0.1:8008/health`

2) **最小真实推理评测闭环**（act_only_expected，20条）  
- MODEL trace：`runs/<RID_MODEL>/model/trace.jsonl`
- RULE  trace：`runs/<RID_RULE>/rule/trace.jsonl`
- A/B 报告：`runs/<OUTDIR>/ab_report.md`

3) **可回归脚本（One-click repro）**  
- `./tools/day08/repro_act_only_expected.sh`  
  （可以一键生成 RID_MODEL/RID_RULE，并输出最终 RID）

---

## 1. 环境与前置

- 工程目录：`/root/ros2_ws_real`
- ROS2：Humble（已 source）
- sim_backend：可运行
- skill_server：可运行（Action server `/robot/execute_skill` 存在）
- OpenVLA venv：`/root/autodl-tmp/openvla/.venv_openvla/bin/python`

### 1.1 基础 Bringup（sim + skill）

目标：先保证系统底座可用，避免把“推理失败”和“机器人服务不可用”混在一起。

验证点（你已通过）：
- `./hand_run up` 能把 sim_backend + skill_server 拉起
- `ros2 action info /robot/execute_skill` 显示 action server `/skill_server`

---

## 2. OpenVLA 推理服务启动（关键：**trust_remote_code + dtype一致**）

### 2.1 已知正确的启动命令（最终稳定版本）

> 说明：  
> - OpenVLA 的 HF repo 含 custom code，必须 `trust_remote_code=True`（否则会在 nohup 下卡 prompt 或报错）。  
> - dtype 必须与模型权重/偏置一致，否则会出现 `Input type ... and bias type ... should be the same`。  
> - 本日最终跑通使用 `float16`。

启动命令（你最后成功用的那条）：

```bash
nohup env \
  HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1 HF_ENDPOINT=https://hf-mirror.com HF_HOME=/root/autodl-tmp/hf HF_HUB_DISABLE_XET=1 \
  OPENVLA_MODEL_ID=openvla/openvla-7b OPENVLA_DEVICE=cuda OPENVLA_DTYPE=float16 \
  /root/autodl-tmp/openvla/.venv_openvla/bin/python -m uvicorn tools.openvla_server.policy_server:app \
  --host 127.0.0.1 --port 8008 --log-level info \
  > /tmp/openvla_policy_server.log 2>&1 &
 2.1 已知正确的启动命令（最终稳定版本）


### 2.2 服务健康检查（必须 Gate）
curl -i --max-time 2 http://127.0.0.1:8008/health
成功样例（你已看到）：
{"ok":true,"model_id":"openvla/openvla-7b","device":"cuda","dtype":"torch.float16"}
3. /act 真推理验证（native OpenVLA I/O，不改 OpenVLA 标准）
3.1 /act 必要字段（导致 422 的根因）

/act 的 schema 至少需要：

instruction: str

image_b64: str （缺它会 422）

unnorm_key: str（你用 bridge_orig）

缺字段时的典型 422（你已复现）：

{"detail":[{"type":"missing","loc":["body","image_b64"],"msg":"Field required",...}]}

3.2 单次 /act 成功回包（你已成功）

成功样例（200）：

{
  "action":[...7 floats...],
  "latency_ms":1340,
  "model_id":"openvla/openvla-7b"
}

3.3 关键坑：OpenVLA 输出 action 的类型/shape（ndarray vs list）

你遇到过：

unexpected action shape: <class 'numpy.ndarray'> len=NA

结论：这是集成层的“规整问题”，不是“要改 OpenVLA 标准”。
正确做法是：保持 /act 的标准输出为 action[7]，服务端把 ndarray 转 list（或 squeeze 后转 list）。
（你们已在 policy_server.py 里做过多次尝试；中间出现过 syntax error / torch 未定义等事故，最终回归到可运行版本。）

4. Eval Harness 接入 /act（最小闭环：act_only_expected）
4.1 为什么最开始 100% fallback？

原因链路（最终定位很清楚）：

tools/eval/run_eval.py 的 model_policy 默认只发：{"instruction":..., "obs":...}

但 OpenVLA /act 强制需要 image_b64

所以服务返回 422 → eval 记录为 model_call_error:HTTPError 422 → 触发 fallback

trace 里表现为：

raw_action_null = 100

fallback = 100

top reason: HTTPError 422 Unprocessable Entity

4.2 最小修复策略（不改 OpenVLA 标准；修我们 eval 输入）

原则：以 OpenVLA 官方 /act schema 为准。
因此我们在 eval 侧补齐 image_b64（从 case 的 image_path 读图片并 base64）。

实践上为了最小闭环，我们先做一个小 evalset：

data/mixed_regression/manifest_act_only_expected.jsonl（20条）

每条都带 image_path，且带 expected_skill（用于匹配统计）

4.3 act_only_expected 跑通结果（你已成功）

你最终复现实测（脚本输出）：

./tools/day08/repro_act_only_expected.sh
# 输出：
# [OK] RID_MODEL=...
# [OK] RID_RULE=...


并成功得到 A/B 报告（核心指标如下）：

RULE（20条）

exec_success_rate: 1.0

fallback_rate: 0.0

match_rate: 1.0

total_latency_ms_mean: 758.35

policy_latency_ms_mean: ~0

MODEL（20条）

exec_success_rate: 1.0

fallback_rate: 0.0

match_rate: 1.0

total_latency_ms_mean: 1156.75

policy_latency_ms_mean: 399.25

解释（面试口径）：

目前 act_only_expected 是“闭环验证集”，重点证明：
OpenVLA 真推理→产出动作→封装为 skill action→成功执行 的端到端链路稳定、可回归。

match_rate=1.0 说明“这一批指令（wave/hold）在当前封装映射下能与期望一致”。

MODEL 相比 RULE 延迟更高是预期：多了模型推理与图像处理。

5. 是否影响最终 Day8–Day10 计划？（结论）

不会负面影响，反而是 Day8 的关键里程碑。

原因：

Day7 只是“ModelPolicy slot-in + 对照可跑 + 可回退”，但仍可能是 stub/非真实推理。

Day8 需要的证据是“真实推理 + 可回归 + 可解释失败”。

我们今天把最大的风险（/act schema、dtype一致、trust_remote_code、eval 输入缺图导致 422）全部清掉，并且固化成一键 repro。

唯一需要注意的“范围控制”：

act_only_expected 只是最小闭环，不代表通用任务能力；

Day8-3 只需要把“证据包”补齐，不必扩大任务集或引入训练。

6. 闸门制验收（Day8 结束条件）

Day8 Gate（必须同时满足）：

 curl http://127.0.0.1:8008/health 返回 ok 且 dtype/device 符合预期

 /act 对一张图像返回 action 长度 7（200 OK）

 ./tools/day08/repro_act_only_expected.sh 一键输出 RID_MODEL/RID_RULE

 两个 trace 均为 20 行；fallback=0；exec_success=100%

 生成 ab_report.md 且包含 RULE/MODEL 的核心统计

你当前状态：以上均已满足（Day8 可收尾进入 Day9）。