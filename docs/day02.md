# Day02 — 第一次“让它动起来”：把 Day01 的“系统活着”升级成“系统可控”（超新手版）

> **Day02 读者承诺**：你将第一次让系统“按你的指令动起来”，并且能清楚解释：  
> - Day01 的 `sim_backend/skill_server` 与 Day02 的 `/robot/state`、`/robot/cmd`、`/robot/execute_skill` **前后是什么关系**；  
> - 为什么要设计这三个接口（工程化 + 安全可审计的理由）；  
> - 这些接口对应的**代码去哪里看**（用证据链定位，不靠猜）。  
> 最后你会把“输入+状态”录成 rosbag2，形成可回放证据。

---

## 0)  Day01→Day02 的关系

你说：**“Day02 把 Day01 的过程更透明化了”**——这个理解 **基本正确**，但更准确的表述是：

- **Day01**：证明系统**活着**（能启动、有状态输出、有最小证据 bag）。  
- **Day02**：把 Day01 的“黑箱运行”变成**可解释的接口地图**，并进一步证明系统**可控**：你能找到控制入口、发最小控制、用 state 验收、用 bag 固化证据。

> 一句话：**Day01 = 能看到它在说话；Day02 = 你能让它按你的话做，并且说清楚“怎么做到的”。**

---

## 1) Day01 的两个节点（sim_backend / skill_server）是什么？（复习）

- **sim_backend**：模拟执行端（像“身体”）  
  - 接收控制输入（比如关节轨迹）  
  - 更新内部状态  
  - 对外发布 `/robot/state`（状态反馈）

- **skill_server**：技能层执行器（像“教练/执行编排器”）  
  -（后续会）接收 `/robot/execute_skill` 的技能请求  
  - 生成或转发低层控制（发布 `/robot/cmd`）  
  - 读取 `/robot/state` 做闭环验收、失败判定、回退/护栏、trace 记录

---

## 2) Day02 的三个接口是什么？它们和两节点的关系是什么？

你在本项目里真实扫描到的接口是（**事实冻结点**）：

- `/robot/state` → `sensor_msgs/msg/JointState`
- `/robot/cmd` → `trajectory_msgs/msg/JointTrajectory`
- `/robot/execute_skill` → ROS2 Action（类型需用 `ros2 action info` 查）

它们构成的闭环关系可以用一句话记住：

> **cmd 是输入（我想你去哪儿），state 是反馈（你实际在哪儿），execute_skill 是高层入口（我想你做什么技能）。**

### 2.1 用证据验证“谁在发/谁在收”
```bash
ros2 topic info -v /robot/cmd
ros2 topic info -v /robot/state
ros2 action info /robot/execute_skill
```

你已经看到过 `/robot/cmd` 的事实：
- Publisher = `skill_server`
- Subscriber = `sim_backend`

这句话的含义非常重要：
- **skill_server 在发低层控制（cmd）**
- **sim_backend 在执行低层控制（订阅 cmd）**

> 这就是 Day01 的两个节点与 Day02 的“cmd/state”接口如何接起来的。

---

## 3) 为什么要设计 `/robot/state`、`/robot/cmd`、`/robot/execute_skill`？

### 3.1 为什么必须有 `/robot/state`（反馈）
因为没有“反馈”，你永远无法证明控制真的生效——也无法做评测、回归、失败复盘、安全审计。
- 你发了命令但没 state：你不知道它到没到、什么时候到、有没有异常。

### 3.2 为什么要有 `/robot/cmd`（低层控制入口）
`JointTrajectory` 是很典型的机器人控制接口：**告诉系统“某些关节在一定时间内到达某些目标位置”**。
它的好处：
- 最直接、最少变量：新手最快建立“发输入→看反馈”的闭环直觉  
- Debug 利器：当 skill/action 层复杂时，先用 cmd 验证执行端没问题  
- 工程分层：把“执行端（sim_backend/硬件驱动）”与“上层策略”解耦

### 3.3 为什么还要 `/robot/execute_skill`（高层技能入口）
因为上层策略（未来的 RulePolicy / ModelPolicy / OpenVLA）更适合表达“**做什么技能**”，而不是吐 `JointTrajectory` 这种低层细节：
- 便于 **策略替换**：规则→模型，上层接口不变  
- 便于 **安全护栏与回退**：skill_server 可以在技能层统一做 guardrail/fallback/trace  
- 便于 **审计与复盘**：技能请求比低层轨迹更语义化，适合写进 evidence pack/失败库

> 结论：`cmd/state` 是控制闭环的“最小骨架”，`execute_skill` 是工程化与安全审计的“上层入口”。

---

## 4) 这些接口对应的代码在哪里看？

### 1) sim_backend（执行端：收 /robot/cmd，发 /robot/state）
- 代码入口：`src/<PKG_SIM_BACKEND>/<PATH_TO_NODE>.<cpp|py>`
- 你在这里能看到：
  - `/robot/cmd` 的 subscription（`trajectory_msgs/msg/JointTrajectory`）
  - `/robot/state` 的 publisher（`sensor_msgs/msg/JointState`）

### 2) skill_server（编排端：发 /robot/cmd，提供 /robot/execute_skill）
- 代码入口：`src/<PKG_SKILL_SERVER>/<PATH_TO_NODE>.<cpp|py>`
- 你在这里能看到：
  - `/robot/cmd` 的 publisher
  - `/robot/execute_skill` 的 action server（技能入口）

### 3) 启动入口（Day01/Day02 为什么先 ./hand_run up）
- 启动脚本：`hand_run`
- （如有 launch）launch 文件：`src/<PKG_...>/launch/<xxx>.launch.py`

---

## 5) Day02 实操：最小控制闭环

### 5.1 Preflight
```bash
cd "$(git rev-parse --show-toplevel)"
source /opt/ros/humble/setup.bash
source install/setup.bash

ros2 topic list | grep -E "^/robot/state$|^/robot/cmd$"
ros2 topic echo /robot/state --once
```

### 5.2 发布最小控制（推荐连续发布 2 秒，更稳）
> 系统里关节名是 `joint1`。如果读者看到不是 joint1，就替换成实际 name。

```bash
ros2 topic pub /robot/cmd trajectory_msgs/msg/JointTrajectory "{
  joint_names: ['joint1'],
  points: [{positions: [0.05], time_from_start: {sec: 1, nanosec: 0}}]
}" --rate 10 --times 20
```

### 5.3 严格验收（必须看到 state 变化）
```bash
ros2 topic echo /robot/state --once
sleep 1
ros2 topic echo /robot/state --once
```

✅ **通过判据**：`position`（对应 joint1）出现接近 `0.05` 的值。

### 5.4 回位（安全结束）
```bash
ros2 topic pub --once /robot/cmd trajectory_msgs/msg/JointTrajectory "{
  joint_names: ['joint1'],
  points: [{positions: [0.0], time_from_start: {sec: 1, nanosec: 0}}]
}"
```

---

## 6) 证据固化：把“输入 + 状态”一起录入 rosbag2（强烈建议）

```bash
mkdir -p artifacts/day02
timeout 12 ros2 bag record -o artifacts/day02/control_bag2 /robot/state /robot/cmd
```

录制期间（另一个终端）发两段（到 0.05，再回 0.0）：
```bash
ros2 topic pub /robot/cmd trajectory_msgs/msg/JointTrajectory "{
  joint_names: ['joint1'],
  points: [{positions: [0.05], time_from_start: {sec: 1, nanosec: 0}}]
}" --rate 10 --times 20
sleep 1
ros2 topic pub /robot/cmd trajectory_msgs/msg/JointTrajectory "{
  joint_names: ['joint1'],
  points: [{positions: [0.0], time_from_start: {sec: 1, nanosec: 0}}]
}" --rate 10 --times 20
```

**强验收（必须做）**：
```bash
ros2 bag info artifacts/day02/control_bag2
```
✅ 通过判据：
- `/robot/state` Count > 0  
- `/robot/cmd` Count > 1  
- Duration ≈ 12s（略小正常）

---

## 7) execute_skill

Day02 用 `/robot/cmd` 是为了“最少变量”证明系统可控。  
但在后续 Day03/Day04（以及更后面的策略对照评测）里，你会更偏向走 **`/robot/execute_skill`**：

- **Day03/Day04**：把 skill 调用写成可回归脚本（send_goal → 观察 feedback/result → 失败库记录）
- **策略插槽/对照评测阶段**：RulePolicy / ModelPolicy 更适合输出“技能请求”，由 skill_server 负责把它转成 `/robot/cmd`，并统一做 guardrail/fallback/trace

> 换句话说：**Day02 用 cmd 建立控制直觉；后面用 execute_skill 建立工程化与安全审计主线。**

---

## 8) 新手常见坑

1) **刚重启扫不到任何接口**  
→ 先 bringup（`./hand_run up`），否则 ROS 图为空。

2) **发了 cmd 但 state 不变**  
→ `joint_names` 写错：先 `ros2 topic echo /robot/state --once`，复制 name。

3) **只录到 1 条 cmd**  
→ 录制窗口太短：用 12 秒窗口 + 连续发布（本说明书已默认这样做）。

4) **`head |` 导致 BrokenPipeError**  
→ 无害；想干净用 `timeout 2 ros2 topic echo /robot/state`。

---

## 9) 本日产物
- ✅ `docs/day02.md`（应提交）
- ❌ `artifacts/day02/control_bag2/`（运行产物，不提交）

---

## 10) 下一天（Day03）
Day03 会把 Day02 的闭环**脚本化**：一条命令完成 bringup→动一下→回位→录证据→验收，并开始把“失败/异常”结构化写入失败库。
