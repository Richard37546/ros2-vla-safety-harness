# Day01 — Bringup 最小闭环：让系统“有身体、能说话、可回放”（可收藏版）

> **Day01 读者承诺**：只要你已通过 Day0，本 Day01 会让你在 **30 秒内**看到 `/robot/state` 的真实输出，并在 **1 分钟内**录制一个可回放的 rosbag2 作为证据。  
> **这一步为什么重要**：从今天起，你不再是“代码存在”，而是拥有一个 **可执行（有后端） / 可观测（有状态） / 可复现（可回放）** 的机器人系统地基。后续的指标、失败库、安全护栏、模型接入（OpenVLA slot-in）才有落脚点。

---

## 0) 核心概念（零基础必读）

### sim_backend 是什么？
- **一句话**：模拟出来的“机器人身体/执行端”（替代真实硬件）。
- **它做什么**：接收控制（cmd/skill 分解后的低层指令），并持续发布状态（例如 `/robot/state`）。

### skill_server 是什么？
- **一句话**：技能执行器（接单 + 编排 + 监控 + 判定成败 + 记录证据）。
- **它做什么**：接收高层技能请求（通常是 Action/Service），拆成步骤执行，并盯着 `/robot/state` 做闭环验收；异常时触发 guardrail/fallback，并在 trace 中记录原因。

### 二者的关联（闭环例子，强关联版）
把系统想象成“教练带你在模拟器里练车”：
- **sim_backend（模拟器）**不断“吐状态”（车速/位置），对应 `/robot/state` 持续发布；
- **skill_server（教练）**接收“开到某个位置”的技能请求，然后发出控制，并持续读取 `/robot/state` 判断是否到位；若超时/越界，就中止并回退。

**所以 Day01 的本质**：确认“模拟器在说话（state 有输出）”，并为后续“教练发指令（技能执行）”打地基。

---

## 1) 今日你需要掌握的 3 个可迁移能力

1. **Bringup 思维**：机器人系统 = 多节点协作，不是单脚本。
2. **最小可观测性三件套**：  
   - `ros2 node list`（节点在不在）  
   - `ros2 topic list`（关键 topic 在不在）  
   - `ros2 topic echo --once`（有没有真实数据）
3. **证据链能力**：会用 rosbag2 录制 + 回放，证明“可复现”。

---

## 2) 前置条件（必须满足）

- Day0 已通过：ROS2 Humble 可用 + workspace 已构建（存在 `install/setup.bash`）。
- 建议每个终端都执行（不要偷懒）：

```bash
source /opt/ros/humble/setup.bash
source install/setup.bash
```

> 小技巧：下面所有命令都用“自动定位仓库根”，不依赖 `/root/...` 这种硬编码路径。

---

## 3) Task 1 — Bringup：启动最小执行链路（sim_backend + skill_server）

### 操作（A类：可复制）
```bash
cd "$(git rev-parse --show-toplevel)"
source /opt/ros/humble/setup.bash
source install/setup.bash

./hand_run up
```

### 验收（A类：可复制）
```bash
ros2 node list | head
ros2 topic list | grep -E "^/robot/state$"
ros2 topic echo /robot/state --once
```

### ✅ 通过判据（Checklist）
- [ ] `ros2 topic list` 中出现 `/robot/state`
- [ ] `ros2 topic echo --once /robot/state` 打印出一条消息（通常包含 `name/position`）
- [ ] （可选加分）看到稳定频率：
  ```bash
  ros2 topic hz /robot/state -w 50
  ```

> **为什么验这个**：Day01 先点亮“反馈端”（state）。没有 state，后续技能执行无法判断成功/失败，也无法形成可审计 trace。

---

## 4) Task 2 — 录制 5 秒 rosbag（留下可审计证据）

### 操作（A类：可复制）
```bash
cd "$(git rev-parse --show-toplevel)"
source /opt/ros/humble/setup.bash
source install/setup.bash

mkdir -p artifacts/day01
timeout 5 ros2 bag record -o artifacts/day01/state_bag /robot/state
```

### 验收（A类：可复制）
```bash
ls -la artifacts/day01
ls -la artifacts/day01/state_bag*
ros2 bag info artifacts/day01/state_bag
```

### ✅ 通过判据（Checklist）
- [ ] 目录 `artifacts/day01/state_bag*` 存在，且 `.db3` 文件大小 > 0
- [ ] `ros2 bag info` 中：
  - topic 包含 `/robot/state`
  - Type 合理（常见为 `sensor_msgs/msg/JointState`）
  - Count > 0
  - Duration ≈ 5s（略小一点正常）

> 说明：`artifacts/` 是运行产物，默认 gitignore，**不提交**到 GitHub。我们只把“怎么生成”写进文档。

---

## 5) Task 3 — 回放 bag（证明可复现，不是偶然）

### 终端 A（回放）
```bash
cd "$(git rev-parse --show-toplevel)"
source /opt/ros/humble/setup.bash
source install/setup.bash

ros2 bag play artifacts/day01/state_bag
```

### 终端 B（监听）
```bash
cd "$(git rev-parse --show-toplevel)"
source /opt/ros/humble/setup.bash
source install/setup.bash

ros2 topic echo /robot/state --once
```

### ✅ 通过判据
- [ ] 回放期间，监听端能再次收到 `/robot/state` 的消息

---

## 6) 本日产物（Artifacts）

- ✅ 文档（进 Git）：`docs/day01.md`
- ❌ 运行证据（不进 Git）：`artifacts/day01/state_bag/`（rosbag2）

---

## 7) Troubleshooting（最常见 3 个坑）

### 7.1 看不到 `/robot/state`
**症状**：`ros2 topic list` 没有 `/robot/state`  
**最可能原因**：bringup 没起来 / 没 source workspace  
**最小修复**：
```bash
cd "$(git rev-parse --show-toplevel)"
source /opt/ros/humble/setup.bash
source install/setup.bash
./hand_run up
ros2 topic list | grep -E "^/robot/state$"
```

### 7.2 `ros2` 命令找不到
**最可能原因**：没 source ROS2  
**最小修复**：
```bash
source /opt/ros/humble/setup.bash
```

### 7.3 bag 录制失败 / info 为空
**最可能原因**：topic 写错 / 录制时 `/robot/state` 实际没在发布  
**最小定位**：
```bash
ros2 topic list | head
ros2 topic echo /robot/state --once
ros2 bag info artifacts/day01/state_bag
```

---

## 8) 下一天（Day02）会做什么
Day01 已证明系统“能启动 + 有状态 + 可回放”。  
Day02 将把闭环从“有状态输出”推进到“能发起最小控制/技能请求 + 记录失败”，让系统不仅能说话，还能执行，并被回归框架捕捉。
