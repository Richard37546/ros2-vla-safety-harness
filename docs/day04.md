# Day04｜技能层 Skill API：Orchestrator → Skill Server → v0 Topic（带 metrics_report + failures）

## 0) 复习 Day03
Day03 你完成的是“**门禁回归**”的底座：用一条命令把 **build/bringup → 等 /robot/state → 录证据 → 写 summary** 串起来，并把证据固定落到仓库内的相对路径（`metrics/`、`artifacts/`）。

这件事的价值是：  
- **底层 v0 topic 链路是可回归的**（不靠你手工操作）  
- 任何人都能用同一套命令复现“系统是否健康”，并留下审计证据

Day04 要做的升级是：**上层不再直接碰 `/robot/cmd`**（底层控制），而是通过“技能层 Skill API（Action）”来控制机器人，并且把每次运行的结果变成结构化证据（`step6_metrics_report.json` + `metrics_report.json`）。

---

## 1) Day04 目标（今天交付什么｜可验收承诺）
### 1.1 一句话目标
把系统从“直接发 `/robot/cmd`”升级为：  
**上层只调用 `/robot/execute_skill`（Action），由 Skill Server 把技能翻译成 `/robot/cmd`；每次回归自动落盘 metrics_report，失败可归档到 failures。**

### 1.2 成功标准（必须同时满足）
一次运行（脚本会生成 `<RUN_ID>`）后，必须出现：

- `metrics/day04/<RUN_ID>/step6_metrics_report.json`
- `metrics/day04/<RUN_ID>/metrics_report.json`
- `artifacts/day04/<RUN_ID>/logs/`
  - 至少包含：`skill_server.log`、`orchestrator.log`

> 你已验证通过的样例（示例 RUN_ID）：
> - `metrics/day04/20260226_135002/step6_metrics_report.json`
> - `metrics/day04/20260226_135002/metrics_report.json`
> - `artifacts/day04/20260226_135002/logs/`

---

## 2) Day04 新增部件（重点解释｜是什么｜放哪｜干嘛｜为什么需要）
> 这一节是 Day04 最重要的“读者地图”。你只要读懂这里，就知道整套系统为什么是工程化的，而不是“能跑一次”。

### 2.1 三层分工（你今天搭出来的链路）
#### A) Orchestrator（Python：调度/护栏层）
- **它是什么**：一个“上层客户端”（Action Client），只负责“提出技能请求 + 记录结果 + 做护栏”  
- **它做什么**（Day04 最小版）：
  - 调用 `/robot/execute_skill`（Action）
  - 记录每次调用的 ok/失败原因/耗时
  - 把结果写成结构化报告（`step6_metrics_report.json`）
- **它不做什么**：**绝不直接发布 `/robot/cmd`**  
- **在哪里**：
  - 代码：`src/hand_orchestrator/hand_orchestrator/`
  - 入口：`hand_orchestrator.demo:main`
  - 配置：`src/hand_orchestrator/config/orchestrator.yaml`

#### B) Skill Server（C++：技能/闸门层）
- **它是什么**：一个“技能服务端”（Action Server），对外提供 `/robot/execute_skill`  
- **它做什么**：
  - 校验参数（非法就拒绝）
  - 按技能把请求翻译成底层控制（对内发布 `/robot/cmd`）
  - 输出日志（便于定位失败原因）
- **在哪里**：
  - 代码：`src/hand_skill_server/`
  - 可执行（build 后）：`install/lib/hand_skill_server/skill_server`

#### C) v0 Topic 接口（底层后端层｜Day1–3 已冻结）
- **关键接口**：
  - `/robot/state`：状态反馈（没有它，就没法判断执行是否有效）
  - `/robot/cmd`：底层控制（Day04 起，上层不直接碰它）

---

### 2.2 “Skill API 契约”是什么（hand_skill_interfaces）
- **它是什么**：Action 的协议定义（客户端和服务端都必须一致）  
- **为什么必须单独成包**：  
  以后你换 orchestrator、换 skill_server、甚至换成 OpenVLA/Agent，都必须用同一份“接口契约”，否则工程会碎裂。  
- **在哪里**：`src/hand_skill_interfaces/`（build 后生成 Python/C++ 可用接口）

---

### 2.3 Day04 的“一键入口脚本”是什么（tools/day04/run_regression_v02.sh）
- **它是什么**：把 Day04 的三层链路“收口成一条命令”的工程入口  
- **它解决了什么痛点**：
  - 小白不需要记一堆命令
  - 环境污染（conda / overlay 串台）在脚本里处理/自检
  - 运行必须落盘证据：不管 PASS/FAIL 都留 logs + metrics  
- **在哪里**：`tools/day04/run_regression_v02.sh`

---

### 2.4 merge_metrics.py 是干什么的
- `step6_metrics_report.json`：更像“明细”（每次调用记录）  
- `metrics_report.json`：更像“汇总”（统一 schema，便于对比、归档）  
- merge 的意义：后续 Day5+ 会扩展指标，没有汇总层很难做对比。

---

### 2.5 failures/ 是什么
- 失败是工程资产：**可复现、可回归、可对比**  
- Day04 已具备自动归档机制（当所有调用都失败时才会归档）；Day5 会把 failures 做成流水线资产（≥5 代表性失败）。

---

## 3) Day02/Day03/Day04/Day05 的关系
- Day02：底层 v0 topic 控制闭环（直接发 `/robot/cmd`）  
- Day03：底层健康检查门禁化（证据落盘）  
- Day04：上层控制收口到 Action（Skill API），并产结构化指标（step6 + metrics_report）  
- Day05（对齐你的总结）：三角色同时在场 + 一个必产证据 `metrics_report_v03.json`

---

## 4) 运行前置
- OS：Ubuntu 22.04
- ROS2：Humble
- 工作区：本仓库（例：`/root/ros2_ws_v05_clean`）

---

## 5) Day04 操作步骤（小白执行手册｜重点解释回归脚本做了什么）
> 建议开 **两个终端**：A 起底层后端，B 跑 Day04 回归并落盘证据。

### 5.1 终端 A：启动底层后端（让 /robot/state 真有消息）
```bash
cd /root/ros2_ws_v05_clean

set +u
source /opt/ros/humble/setup.bash
source install/setup.bash || true
set -u

./hand_run up
```

通过标准（满足其一即可）：
- 输出里出现 `Gate OK (state + execute_skill)`  
- 或 `ros2 topic echo /robot/state --once` 能打印一条消息

---

### 5.2 终端 B：运行 Day04 一键回归（主入口）
```bash
cd /root/ros2_ws_v05_clean
bash tools/day04/run_regression_v02.sh
```

#### 5.2.1 回归脚本逐步解释
- `[0] run_id`：生成 `<RUN_ID>`，输出归档到 `metrics/day04/<RUN_ID>/`、`artifacts/day04/<RUN_ID>/`  
- `[1] anti-conda / clean env`：降低 conda/环境污染影响  
- `[2] ensure python deps`：确保 empy/catkin_pkg/yaml 等依赖存在  
- `[3] source underlay + overlay`：source humble + 当前 install（包发现/构建基础）  
- `[4] env evidence`：写 `metrics/day04/<RUN_ID>/env.txt`  
- `[5] sanity check / build`：检查二进制与 import；缺失则 colcon build（merged install）  
- `[6] start skill_server`：绝对路径启动 skill_server，写 `skill_server.log`  
- `[7] wait action server`：等待 `/robot/execute_skill` ready  
- `[8] run orchestrator`：运行 `hand_orchestrator.demo:main`，写 `orchestrator.log`，生成 step6 报告  
- `[9] verify step6`：硬验收，不存在就 FAIL 并提示看日志  
- `[10] merge metrics`：生成 `metrics_report.json`  
- `[11] auto failure archive`：当所有调用都失败才归档 failures  
- `[12] stop server`：停止本次启动的 skill_server，避免双 server 干扰

---

## 6) 验收命令（只看文件是否存在）
```bash
cd /root/ros2_ws_v05_clean
RUN=$(ls -1dt metrics/day04/* | head -n 1 | xargs -n1 basename)
echo "RUN=$RUN"

ls -la "metrics/day04/$RUN/step6_metrics_report.json"
ls -la "metrics/day04/$RUN/metrics_report.json"
ls -la "artifacts/day04/$RUN/logs/"
```

（可选）质量检查：至少一个 call OK
```bash
python3 - <<'PY'
import json, glob
p=sorted(glob.glob("metrics/day04/*/step6_metrics_report.json"))[-1]
d=json.load(open(p,"r",encoding="utf-8"))
calls=d.get("calls",[])
print("calls:", len(calls))
print("ok_count:", sum(1 for c in calls if c.get("ok")))
PY
```

---

## 7) 产物怎么读
- `step6_metrics_report.json`：一次 orchestrator run 的明细事实（call 列表、ok/原因/耗时）  
- `metrics_report.json`：统一汇总（便于对比/归档/面试展示）  
- `logs/`：定位失败根因入口（优先看 orchestrator.log）  
- `failures/`：把失败变成资产（可复现、可回归、可对比）

---

## 8) 常见坑（现象 → 最小定位 → 最小修复）
- 写到别的工作区（WS 硬编码）：看 orchestrator.log 的 `[DONE] wrote ...`  
- conda 劫持 python（缺 em/catkin_pkg）：`apt-get install -y python3-empy python3-catkin-pkg`  
- merged install：手工 build 必须 `--merge-install`  
- 多个 action server：脚本启动 skill_server 前需 pkill（你脚本已做）  
- source 时 unbound variable：`set +u; source ...; set -u`

---

## 9) Day05 预告
Day5 是“工程收口/流水线化”的一天：三角色同时在场 + 一个必产证据。

- SimBackend：负责 `/robot/state`  
- SkillServer：挂出 Action `/robot/execute_skill`  
- Orchestrator/Regression：等 state → 调用 skill → 落盘报告  
- 证据：`metrics_report_v03.json`（无论 pass/fail 必产）

---

## 10) 附录
看日志：
```bash
RUN=$(ls -1dt artifacts/day04/* | head -n 1 | xargs -n1 basename)
tail -n 120 "artifacts/day04/$RUN/logs/orchestrator.log"
tail -n 120 "artifacts/day04/$RUN/logs/skill_server.log"
```
