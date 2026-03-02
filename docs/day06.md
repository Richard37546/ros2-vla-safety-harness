# Day06｜一键流水线（day06_full）与 v0.4 Evidence Pack

> 适用对象：第一次接触本仓库的读者。  
> 文档路径统一使用 **repo 内相对路径**；终端命令允许使用真实路径（例如 `/root/...`）。

---

## 0) 复习前一日（Day05 回顾）

Day05 已经把执行链路跑通，并形成可复现的“证据落盘”习惯：

- bringup：能够拉起执行链路（sim_backend / skill_server 等）
- gate：能够用最小命令验证关键依赖存在（例如 `/robot/state` 与 `/robot/execute_skill`）
- 回归：能够执行一次回归并落盘（metrics + stdout/env 等）

Day06 的位置：不是重做 Day05，而是把“人工多步”进一步工程化成 **一条命令**，并把落盘产物升级为 **v0.4 三件套（trace / metrics / summary）**，同时把失败样例资产化到 failures v0.2（≥10 条，带责任归因字段）。

---

## 1) Day06 目标与验收口径（v0.4）

### 1.1 一键入口（唯一推荐入口）

- 一键流水线：`./hand_run day06_full`

该命令完成一整套流程：

1) build（强制 `--merge-install`）  
2) bringup（起 sim_backend + skill_server；必要时会起 hand_sim_node）  
3) gate（最小门禁检查）  
4) 运行契约回归：`tools/day06/regression_contract_suite.py`  
5) v0.4 落盘：`trace.jsonl` / `metrics_report_v04.json` / `summary_v04.json`  
6) 生成交付物：`docs/day06.md` 与 `failures/failures_v0_2.jsonl`（≥10）  
7) 自动收尾（auto-down，避免串台）

### 1.2 build 关键硬规则（防复发）

- install 采用 merged layout：build 必须带 `--merge-install`
- Python 固化系统解释器：`/usr/bin/python3`（避免 conda 抢 rclpy / ros2cli）

### 1.3 gate（门禁）口径

Day06 的 gate 至少要求：

- `/robot/state` 能 `--once` 输出一条消息（类型应为 `sensor_msgs/msg/JointState`）
- `/robot/execute_skill` action server 可见且类型正确（`hand_skill_interfaces/action/ExecuteSkill`）

> 备注：某些 bringup 会同时提供 `/hand/state`（HandState）。若系统启用了该链路，gate 也可能额外检查它；以当前仓库脚本输出为准。

### 1.4 必产物（v0.4 evidence pack）

每次 Day06 run 都必须在 **repo 内相对路径**落盘：

- `metrics/day06/<RUN_ID>/trace.jsonl`
- `metrics/day06/<RUN_ID>/metrics_report_v04.json`
- `metrics/day06/<RUN_ID>/summary_v04.json`

并更新/生成：

- `docs/day06.md`
- `failures/failures_v0_2.jsonl`（累计 ≥10 case，含责任归因字段）
- `metrics/day06/<RUN_ID>/cases/*/evidence/*`（每个 case 证据目录）

---

## 2) 一键运行（小白版）

### 2.1 清场（推荐）

```bash
cd /root/ros2_ws_v05_clean
./hand_run down
```

### 2.2 运行 Day06 全流程

```bash
cd /root/ros2_ws_v05_clean
./hand_run day06_full
```

命令结束后，脚本会自动输出类似：

- `docs/day06.md` 的生成位置
- `failures/failures_v0_2.jsonl` 的生成位置
- 最新 `<RUN_ID>` 的目录位置（`metrics/day06/<RUN_ID>/`）
- 自动收尾（auto-down）

> 如需保留服务不自动 down：使用 `./hand_run day06_full --keep`（若脚本支持该参数，以实际实现为准）。

---

## 3) 如何验收产物是否正确（最小检查）

### 3.1 找到最新 RUN_ID

```bash
ls -lt metrics/day06 | head
```

选择最新目录名作为 `<RUN_ID>`。

### 3.2 检查 v0.4 三件套存在且非空

```bash
RUN_ID="<填入最新目录名>"
ls -la metrics/day06/${RUN_ID}/{trace.jsonl,metrics_report_v04.json,summary_v04.json}
```

### 3.3 快速查看内容（不刷屏）

```bash
sed -n '1,120p' metrics/day06/${RUN_ID}/metrics_report_v04.json
sed -n '1,120p' metrics/day06/${RUN_ID}/summary_v04.json
tail -n 10 metrics/day06/${RUN_ID}/trace.jsonl
```

### 3.4 failures v0.2 是否累计 ≥10 条

```bash
ls -la failures/failures_v0_2.jsonl
wc -l failures/failures_v0_2.jsonl
tail -n 3 failures/failures_v0_2.jsonl
```

---

## 4) v0.4 三件套含义（读者能看懂的解释）

### 4.1 metrics_report_v04.json

包含本次回归的 tests 列表。常见字段含义（以实际文件为准）：

- `pass`：整体是否通过
- `tests[]`：每个契约测试的记录，例如：
  - `name`：测试名（如 `hold_success`、`move_to_out_of_limit`）
  - `accepted`：输入是否被系统接受（契约层面是否接收）
  - `success`：执行是否成功
  - `error_code`：错误码（例如非法目标、越界等）

> 设计说明：Day06 常包含一个“失败路径”测试（例如 `move_to_out_of_limit`），其失败是 **按设计预期**，用于证明系统能正确拒绝/归因，因此整体 `pass` 仍可为 true。

### 4.2 summary_v04.json

对本次 run 做最小汇总：

- 成功/失败测试计数
- 备注（例如“某个测试应按设计失败”）

### 4.3 trace.jsonl

按时间序列记录事件（JSONL 一行一个事件），用于审计与回放。常见事件：

- test 开始/结束
- 每个 test 的 accepted/success/error_code

---

## 5) failures v0.2（失败库）如何理解

`failures/failures_v0_2.jsonl` 是可追加的失败样例数据库，每行一个 case。常见字段（以实际文件为准）：

- `case_id`：唯一标识（通常包含 run_id + test_name）
- `run_id`：对应的 Day06 RUN_ID
- `test_name`：测试名
- `success / accepted / error_code`
- `responsibility`：责任归因字段（例如 `policy_error` / `execution_error` 等）
- `refs`：证据路径引用（trace/metrics/summary + evidence_dir）

该文件用于后续做：
- 回归对比（同一失败是否复发）
- 责任归因统计
- 面试/审计时的“可复现证据链”

---

## 6) 本日真实踩坑与修复（简要）

### 6.1 产物落盘到旧工作区 `/root/ros2_ws_real`

曾出现“在 v05_clean 运行，却写到 ros2_ws_real”的问题。  
修复方式：去除 `tools/day06/*` 中对旧路径的硬编码，统一从 repo root 自动探测工作区。

### 6.2 merged install 与 Python/conda 污染

- merged layout：build 必须 `--merge-install`
- Python：固化 `/usr/bin/python3`，并在脚本内做 minimal anti-conda（仅对本进程生效）

---

## 7) Day07 预告

Day07 的目标（Gate2）：在 不改动 Policy Contract v0 的前提下，将 OpenVLA 作为 ModelPolicy 插槽接入现有 ROS2 控制链路，交付一套 可调用、可对照评测、可回退、可追溯（trace/metrics/failures 落盘） 的最小闭环。

Day07 将重点完成：

模型依赖隔离：OpenVLA 运行在独立 venv + 独立 openvla_server（FastAPI/uvicorn），避免污染 ROS2 工程环境。

AB 对照评测：同一套 evalset 下跑 policy=rule vs policy=model，自动生成 runs/<RUN_ID>/ab_report.md 与对应 trace/metrics/summary。

可解释回退：模型超时/非法输出/不可解析时自动 fallback 到 RulePolicy，并把 fallback_reason 写入 trace 与 metrics。

失败库升级：将“模型接入相关失败”固化进 failures（jsonl，带 run_id 与证据引用）。

一键化防复发：落地 ./hand_run day07_full（含 lock），固化启动、门禁、评测、落盘与收尾。

工程坑硬化：把 conda 污染（libstdc++/GLIBCXX 等导致节点/服务起不来）做成可复现+可规避的启动策略与脚本硬化，并修掉各类隐藏致命点（URL 污染、schema 422、离线 snapshot 路径、trust_remote_code 等），保证 Day7 全链路稳定一键跑完并生成报告。