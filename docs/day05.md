# Day05｜工程收口与流水线化（v0.5 Evidence Pack）

> 适用对象：第一次接触本仓库的读者（小白优先）。  
> 文档路径统一使用 **repo 内相对路径**；命令允许使用真实机器路径（例如 `/root/...`）。

---

## 0) 复习前一日（Day04 回顾）

Day04 已完成“分层执行链路”并能产出基础证据：

- **Orchestrator（调度层）**：作为 Action Client 触发技能执行（不直接碰 `/robot/cmd`）
- **Skill Server（技能层）**：提供 `/robot/execute_skill`（Action Server），内部再发布 `/robot/cmd`
- **v0 topics（底层）**：`/robot/state`（状态）与 `/robot/cmd`（控制）已冻结

Day05 的位置：在 Day04 “能跑”的基础上，把启动与回归流程进一步**工程化**，让结果更可复现、更易验收。

---

## 1) Day05 目标与验收口径（v0.5）

### 1.1 最小闭环的三个角色

1) **sim_backend**：发布 `/robot/state`（`sensor_msgs/msg/JointState`）
2) **skill_server**：提供 `/robot/execute_skill`（`hand_skill_interfaces/action/ExecuteSkill`）
3) **hand_sim_node**：发布 `/hand/state`（`hand_interfaces/msg/HandState`）

> 说明：`/hand/state` 是“回归/诊断友好状态”，包含 `status_code` 与 `error_bits`，因此 Orchestrator 依赖它。  
> `/robot/state` 是通用 JointState（类型不同，不能简单 relay 成 HandState）。

### 1.2 Gate（三项必须同时满足）

- Gate#1：`/robot/state` 能 `--once` 输出一条消息
- Gate#2：`/hand/state` 能 `--once` 输出一条消息
- Gate#3：`/robot/execute_skill` 可见且类型正确

### 1.3 必产证据（无论 pass/fail）

- `metrics/day05/<RUN_ID>/metrics_report_v03.json`
- `artifacts/day05/<RUN_ID>/env.txt`
- `artifacts/day05/<RUN_ID>/logs/regression_stdout.txt`

---

## 2) 关键修复链（简要）

Day05 实际踩过的高频问题与本日口径：

- **旧工作区硬编码**（例如 `/root/ros2_ws_real`）会导致可执行/路径找不到：统一改为 WS/repo root 推导，避免写死旧路径。
- **Gate 子 shell 丢 ROS 环境**会出现 `ros2: command not found`：Gate 检查避免使用会重置环境的 login shell；以当前 shell 的 ROS 环境为准。
- **/hand/state 没发布**会导致 Orchestrator 一直等待：sim 场景必须启动 `hand_sim_node`，并建议并入 bringup。

---

## 3) 最终可复现执行流程（小白版）

> 建议：每次跑证据链前先清场，避免重复进程造成 `/hand/state` publisher=2（串台）。

### 3.1 清场

```bash
cd /root/ros2_ws_v05_clean
./hand_run down
```

### 3.2 一键启动（bringup）

```bash
cd /root/ros2_ws_v05_clean
./hand_run up
```

期望看到类似输出（示意）：

- `[UP] sim_backend ...`
- `[UP] skill_server ...`
- `[UP] hand_sim_node ...`
- `[PASS] Gate OK (robot_state + hand_state + execute_skill)`
- `[OK] services up`

### 3.3 Gate 验收（避免 `| head`，用 sed 截行更干净）

> `ros2 ... | head` 可能触发 `BrokenPipeError`（管道被 head 提前关闭导致），不是系统故障。

```bash
ros2 topic info /robot/state -v | sed -n '1,25p'
ros2 topic info /hand/state  -v | sed -n '1,60p'
ros2 action list -t | grep -E '^/robot/execute_skill' || echo "[FAIL] execute_skill missing"
```

### 3.4 回归执行（rule）

仓库已提供回归入口：

- `tools/day05/run_regression_v03.sh`

示例：

```bash
cd /root/ros2_ws_v05_clean
RUN_ID="day05_rule_$(date -u +%Y%m%d_%H%M%S)"
export RUN_ID

# Orchestrator 入口（已验证可用）
export ORCH_CMD="ros2 run hand_orchestrator hand_orchestrator_node"

bash tools/day05/run_regression_v03.sh rule
```

### 3.5 产物验收（必产）

```bash
cat "metrics/day05/${RUN_ID}/metrics_report_v03.json"
tail -n 80 "artifacts/day05/${RUN_ID}/logs/regression_stdout.txt"
```

成功特征（示例）：
- report 中 `pass=true`
- stdout 末尾出现 `PASS: all goals reached with constraints.`

---

## 4) Evidence Pack（Day05 产物说明）

- **metrics**：`metrics/day05/<RUN_ID>/metrics_report_v03.json`
- **artifacts**：
  - `artifacts/day05/<RUN_ID>/env.txt`（环境快照，便于排查 conda/路径劫持）
  - `artifacts/day05/<RUN_ID>/logs/regression_stdout.txt`（回归 stdout 证据）

---

## 5) 失败案例（可复现）

目标：把失败也变成资产（同样落盘 v03 report + stdout + env），用于后续回归对比。

### 5.1 推荐跑法：使用仓库脚本

- 回归入口：`tools/day05/run_regression_v03.sh`
- 如仓库中已有 failures 一键脚本（例如 `tools/day05/run_failures_quick.sh`），直接执行即可。

### 5.2 若需要手动复现（不需要反复手动开关 bringup）

使用同一套路：每个 case 都先 `down` 再 `up`，然后制造单一故障，再跑 runner。

**Case A｜/hand/state 缺失（HandState publisher=0）**
```bash
./hand_run down && ./hand_run up
pkill -f hand_sim_node || true
RUN_ID="f_hand_state_missing_$(date -u +%Y%m%d_%H%M%S)"; export RUN_ID
export ORCH_CMD="ros2 run hand_orchestrator hand_orchestrator_node"
bash tools/day05/run_regression_v03.sh rule || true
```

**Case B｜Action server 缺失（/robot/execute_skill 不可见）**
```bash
./hand_run down && ./hand_run up
pkill -f skill_server || true
RUN_ID="f_action_missing_$(date -u +%Y%m%d_%H%M%S)"; export RUN_ID
export ORCH_CMD="ros2 run hand_orchestrator hand_orchestrator_node"
bash tools/day05/run_regression_v03.sh rule || true
```

**Case C｜/robot/state 缺失**
```bash
./hand_run down && ./hand_run up
pkill -f sim_backend || true
RUN_ID="f_robot_state_missing_$(date -u +%Y%m%d_%H%M%S)"; export RUN_ID
export ORCH_CMD="ros2 run hand_orchestrator hand_orchestrator_node"
bash tools/day05/run_regression_v03.sh rule || true
```

**Case D｜ORCH_CMD 未设置（脚本级失败）**
```bash
./hand_run down && ./hand_run up
unset ORCH_CMD || true
RUN_ID="f_orch_cmd_not_set_$(date -u +%Y%m%d_%H%M%S)"; export RUN_ID
bash tools/day05/run_regression_v03.sh rule || true
```

**Case E｜Orchestrator 命令无效（非 0 返回码）**
```bash
./hand_run down && ./hand_run up
RUN_ID="f_orch_cmd_invalid_$(date -u +%Y%m%d_%H%M%S)"; export RUN_ID
export ORCH_CMD="ros2 run hand_orchestrator DOES_NOT_EXIST"
bash tools/day05/run_regression_v03.sh rule || true
```

失败验收（每个 case 都必须满足）：
- `metrics/day05/<RUN_ID>/metrics_report_v03.json` 存在
- `artifacts/day05/<RUN_ID>/logs/regression_stdout.txt` 存在
- `pass=false` 且 `fail_reason` 有归因（例如 `state_timeout` / `action_server_not_ready` / `orch_cmd_not_set` / `orchestrator_rc_*`）

---

## 6) 已知坑（只列 Day05 实际遇到的）

- `/hand/state` topic 存在但 **publisher=0**：Orchestrator 会一直等待
- `/hand/state` **publisher=2**（重复启动 `hand_sim_node`）：先 `down` 再 `up`，必要时 `pkill -f hand_sim_node`
- `ros2 ... | head` 触发 `BrokenPipeError`：改用 `sed -n '1,XXp'`

---

## 7) Day06 预告（与后续工作对齐）

Day06 的工作重点不再是“跑通一次”，而是把 Day05 的流程进一步**产品化/流水线化**：

- 一键全链路：`./hand_run day06_full`（自动 build `--merge-install` → 启动 → 门禁 → 回归 → 落盘 → 自动收尾）
- 固化两类高频坑：
  - install 是 merged layout：build 必须带 `--merge-install`
  - conda 抢 Python：固化系统 `/usr/bin/python3` + 正确 source
- 回归产物升级到 v0.4：每次回归必产
  - `trace.jsonl`
  - `metrics_report_v04.json`
  - `summary_v04.json`
- failures 资产化：`failures/failures_v0_2.jsonl`（累计 ≥10 case，带责任归因字段）
- 契约冻结：`docs/policy_contract_v0.md`

