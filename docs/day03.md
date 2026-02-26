# Day03｜门禁回归：一键 build/bringup → 收 /robot/state → 录 bag → 生成 metrics

## 0) 复习 Day02（承上启下｜小白 60 秒）
Day02 你已经做成了两件“后面所有回归都离不开”的事：

1) **冻结了底层 v0 Topic 接口（不再靠猜）**  
你已经确认系统里真实存在并可用的底层接口（典型是）：
- `/robot/state`（JointState）
- `/robot/cmd`（JointTrajectory）

2) **证明了最小控制闭环成立（链路是真的）**  
你能发控制，然后从 `/robot/state` 看到状态按预期变化。  
这说明：后端链路不是“只有 topic 名”，而是真的能动、能反馈。

> Day03 要做的事：把 Day02 这种“我手动跑一次能成功”的状态，升级成“任何人按文档一条命令就能重复成功，并且自动留下证据（bag + summary）”。

---

## 1) Day03 目标（更详细｜今天必须交付什么）
Day03 的目标不是“又跑了一次”，而是交付一个**门禁回归（Regression Gate）**：  
以后你每次改代码 / 改配置 / 换机器，都能用它快速判断“系统仍然健康”，并留下可审计证据。

### 1.1 今天交付的能力清单（缺一项都不算完成）
- **能力 A：一键可重复执行**  
  在 repo 根目录运行：
  - `bash tools/day03/run_regression.sh`  
  就能从头跑完关键步骤，不需要手工拼命令。

- **能力 B：证据自动落盘（必须是 repo 内相对路径）**  
  每次运行自动生成 `<run_id>`（例如时间戳），并在 repo 内产出两类证据：
  - **摘要证据**：`metrics/day03/<run_id>/summary.txt`  
    用来回答：这次跑了什么、环境是什么、哪些步骤成功/失败、失败点在哪里。
  - **可回放证据**：`artifacts/day03/<run_id>/bag_day03/metadata.yaml`（以及对应 db3）  
    用来回放验证（例如检查 `/robot/state` 是否真的有消息）。

- **能力 C：门禁包含关键自检（防串台 / 防 conda 污染）**  
  Day03 必须能识别并避免两类“最致命但最隐蔽”的问题：
  1) **overlay 串台**：你在这个 repo 跑，但 ROS2 实际用的是别的 install。
  2) **conda 污染**：构建/运行时偷偷用到了 miniconda 的 python 或 libstdc++。

- **能力 D：有可验证的成功标准（不是主观判断）**  
  文档必须提供**验收命令**，读者运行后看到文件存在/内容合理，就能确认通过。

### 1.2 Day03 最低成功标准（强约束）
只看结果，你必须同时满足：
- 存在：`metrics/day03/<run_id>/summary.txt`
- 存在：`artifacts/day03/<run_id>/bag_day03/metadata.yaml`

你当前最新一次通过的示例（供读者对照）：
- `metrics/day03/20260226_101701/summary.txt`
- `artifacts/day03/20260226_101701/bag_day03/metadata.yaml`

---

## 2) Day03 新出现的部件（是什么｜放哪｜干嘛｜和证据关系）
> 这一节是给小白“建立地图”的：我不懂脚本没关系，但我得知道每个东西干什么。

### 2.1 `tools/day03/run_regression.sh`（总控脚本）
- **它是什么**：Day03 的“唯一入口”，把多个步骤串起来跑。
- **它做什么**（典型顺序，具体以你仓库脚本为准）：  
  1) 环境/overlay 自检（防串台）  
  2) 构建门禁（可选/或只检查产物）  
  3) 启动系统（bringup / backend / 节点）  
  4) 等待 `/robot/state` 真正出消息（不是只存在 topic 名）  
  5) 录 rosbag（把证据写到 artifacts）  
  6) 写 summary（把审计信息写到 metrics）
- **它产出什么**：`metrics/day03/<run_id>/summary.txt` + `artifacts/day03/<run_id>/bag_day03/*`

### 2.2 `tools/day03/colcon_build_test.sh`（构建门禁脚本）
- **它是什么**：专门负责“能不能编过、能不能装进 install”。
- **为什么需要它**：很多问题不是运行期才爆，构建期就已经烂了（例如 python 选错、install 布局不一致）。
- **它关注的关键点**：
  - merged install 布局时必须 `--merge-install`
  - 构建过程中 python 不能被 conda 劫持（你已经遇到过）

### 2.3 “waiter”（等待 `/robot/state` 的逻辑）
- **它是什么**：一个最小等待机制（通常是 rclpy 小脚本或 shell 循环），负责判断“系统真的活了”。
- **为什么需要它**：只看到 topic 名并不等于有数据；回归必须验证“消息可达”。

### 2.4 证据目录规范（必须是 repo 相对路径）
- `artifacts/day03/<run_id>/bag_day03/`：可回放证据（bag）
- `metrics/day03/<run_id>/summary.txt`：可审计摘要（环境/步骤/结果）

---

## 3) Day02 / Day03 / Day04 的关系（为什么 Day03 是桥梁）
### 3.1 Day02 → Day03：从“手工一次成功”升级为“可重复可审计”
- Day02：你能直接操作底层 v0 topic（`/robot/cmd`）并用 `/robot/state` 验证闭环。
- Day03：把这套“底层健康检查”做成**门禁**：一条命令跑完，并落盘证据（bag + summary）。  
  这一步的意义是：后续你做任何工程升级，都能用 Day03 快速判断“底层没坏”。

### 3.2 Day03 → Day04：为“技能层 Skill API（Action）”打地基
你 Day4 的升级点（你已完成的总结）是：  
> **上层不再直接碰 `/robot/cmd`，而是通过 Skill API（Action）控制；并且每次回归自动生成 metrics_report，失败自动归档 failures/**。  

因此 Day03 与 Day04 的关系是：
- Day03 固定住底层 v0 topic 的“健康与证据规范”（让你知道问题是不是出在最底层）。
- Day04 在 Day03 的底座上，引入“三层分层架构”（Orchestrator → Skill Server → v0 Topic），并把可观测性/可复盘做到更工程化（metrics_report + failures 归档）。

> 换句话说：Day03 解决“底层链路可回归”；Day04 解决“工程分层 + 护栏 + 可观测 + 可复盘”，并为未来接 OpenVLA/Agent 预留稳定插槽。

---

## 4) 操作步骤（小白执行手册｜每一步：在哪跑、命令、产出、验收）
> 约定：下面所有命令都在 **repo 根目录** 执行（除非特别说明）。  
> 终端建议：**新开一个干净终端**，避免 conda 污染（你已经被它坑过）。

### Step 0｜进入 repo 根目录（终端 A）
```bash
cd /root/ros2_ws_v05_clean
```
**通过标准**：`ls` 能看到 repo 内容（例如 `src/ tools/ artifacts/ metrics/ ...`）。

### Step 1｜打开“干净 shell”（强烈推荐，避免 conda）
> 如果你确认自己当前终端从未 source conda，也可以跳过；但小白建议永远用这个方式。

```bash
env -i HOME="$HOME" USER="$USER" TERM="$TERM" \
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
bash --noprofile --norc
```

然后在这个干净 shell 里重新进入 repo：
```bash
cd /root/ros2_ws_v05_clean
```

**通过标准**：
```bash
which python3
```
必须输出：`/usr/bin/python3`

### Step 2｜source 正确 overlay（只用本 repo 的 install）
```bash
source /opt/ros/humble/setup.bash
source install/setup.bash
```

**通过标准（最重要两个）**：
```bash
echo "$AMENT_PREFIX_PATH" | tr ':' '\n' | head -n 5
```
前几行应包含本 repo 的 `install`（例如 `/root/ros2_ws_v05_clean/install`）

以及：
```bash
ros2 pkg prefix robot_core_cpp
```
应该能找到包（不再是 Package not found）。

### Step 3｜门禁 1：确认包真的“装进 install”了（ament index）
```bash
ls install/share/ament_index/resource_index/packages | grep -E '^robot_core_cpp$' || echo "FAIL: robot_core_cpp not in install index"
```
**通过标准**：能 grep 到 `robot_core_cpp`，不输出 FAIL。

### Step 4｜门禁 2：构建（如果你刚改过代码/或怀疑 install 不一致）
> 你已经遇到过 merged install 的约束，所以这里固定使用 `--merge-install`。

```bash
colcon build --packages-select robot_core_cpp --symlink-install --merge-install
```

**通过标准**：构建成功；并且（可选）能看到可执行存在：
```bash
ls -la install/lib/robot_core_cpp/robot_core_node || true
```

### Step 5｜门禁 3：确认构建没再被 conda python 劫持（你已验证过一次）
```bash
grep -R "/root/miniconda3/bin/python3" -n build/robot_core_cpp 2>/dev/null || echo "OK: no conda python"
```
**通过标准**：输出 `OK: no conda python`

> 如果这里失败（出现 miniconda python），最小修复是：
> - `rm -rf build/robot_core_cpp install/robot_core_cpp`
> - 重新 build，并强制指定系统 python：
>   `--cmake-args -DPython3_EXECUTABLE=/usr/bin/python3 -DPYTHON_EXECUTABLE=/usr/bin/python3`

### Step 6｜正式执行：一键回归（Day03 的核心）
```bash
bash tools/day03/run_regression.sh
```

**期望产出**（脚本结束后应该出现）：
- `metrics/day03/<run_id>/summary.txt`
- `artifacts/day03/<run_id>/bag_day03/metadata.yaml`

### Step 7｜验收命令（看到文件就算 Day03 通过）
```bash
ls -la metrics/day03/*/summary.txt | tail -n 3
ls -la artifacts/day03/*/bag_day03/metadata.yaml | tail -n 3
```

你这次通过的真实示例：
- `metrics/day03/20260226_101701/summary.txt`
- `artifacts/day03/20260226_101701/bag_day03/metadata.yaml`

### Step 8（可选增强）｜快速验证 bag 不是空的
> 小白常见误区：文件在，但 bag 里没你关心的 topic。

```bash
ros2 bag info artifacts/day03/20260226_101701/bag_day03 | sed -n '1,120p'
```
**通过标准**：能看到你期望的 topic（例如 `/robot/state`）以及合理的 message count/duration。

---

## 5) Day04 预告（按你已完成 Day4 的真实总结微调）
> 这一节只承诺“方向与验收思路”，不写死实现细节；全部基于你提供的 Day4 总结口径。

### Day04 的核心目标（一句话）
把系统从 Day1–3 的“上层直接发 `/robot/cmd` 的底层控制”升级为：  
**上层只调用 Skill API（Action），由 Skill Server 把技能翻译成底层 `/robot/cmd`；并且每次回归自动生成 metrics_report，失败自动归档 failures/**。  

### Day04 的分层链路（你已经搭出来的形态）
- **A) Orchestrator（Python，调度/护栏层）**：只做限频/超时/重试/失败回退；只作为 Action Client 调 `/robot/execute_skill`，**绝不直接发 `/robot/cmd`**。  
- **B) Skill Server（C++，技能/闸门层）**：对外提供 `/robot/execute_skill`（Action Server），对内发布 `/robot/cmd`（把技能翻译成底层控制），并做参数校验/安全拒绝/超时/取消等闸门逻辑。  
- **C) v0 Topic 接口（底层后端层）**：`/robot/state` + `/robot/cmd` 保持不变（Day1–3 已冻结）。

### Day04 的“证据形态”相对 Day03 的升级
- Day03：`summary.txt` + `bag_day03/*`（证明“底层链路健康”）。  
- Day04：在此基础上进一步产出结构化指标：  
  - `metrics/day04/<run_id>/step6_metrics_report.json`（技能调用明细）  
  - `metrics/day04/<run_id>/metrics_report.json`（汇总 schema，merge 后）  
  - 失败时：`failures/day04_auto_failure_<run_id>/README.md`（自动归档）

> 如果你在 Day4 的某些硬指标（例如 failures ≥5、3 个技能、结构化 cancel/timeout 等）还没完全“验收收尾”，建议在 Day4 文档里用“验收脚本”明确打勾项，避免读者误解。

---

## 6) Day03 易踩坑清单（你已踩过 + 团队补充）
> 目标：读者踩坑时不用找你，照着命令就能定位。

### 坑 1：构建时偷偷用了 conda 的 python（你已遇到）
**现象**：日志里出现 `/root/miniconda3/bin/python3 ... package_xml_2_cmake.py`，然后报 `No module named 'catkin_pkg'`。  
**最小定位**：
```bash
cat build/robot_core_cpp/CMakeCache.txt | grep -E "PYTHON|Python3" | head -n 30
```
**最小修复**：
- 清缓存：`rm -rf build/robot_core_cpp install/robot_core_cpp`
- 强制系统 python 重建：
  ```bash
  colcon build --packages-select robot_core_cpp --symlink-install --merge-install \
    --cmake-args -DPython3_EXECUTABLE=/usr/bin/python3 -DPYTHON_EXECUTABLE=/usr/bin/python3
  ```

### 坑 2：overlay 串台（source 了但 ros2 找不到包/或找到别处）
**现象**：`ros2 pkg prefix robot_core_cpp` 报找不到，或 prefix 指向别的工作区。  
**最小定位**：
```bash
echo "$AMENT_PREFIX_PATH" | tr ':' '\n' | head
ros2 pkg prefix robot_core_cpp
```
**最小修复**：新开干净 shell，重新 source `/opt/ros/humble` + `install/setup.bash`。

### 坑 3：merged install 布局导致 colcon 报错（你已定位过）
**现象**：提示 install directory created with layout 'merged'，要求加 `--merge-install`。  
**修复**：统一加 `--merge-install`。

### 坑 4：运行期吃到 conda 的 `libstdc++.so.6`（你 Day3 根因之一）
**现象**：报缺 `GLIBCXX_3.4.30`，并且 `ldd` 指向 `/root/miniconda3/lib/libstdc++.so.6`。  
**最小定位**：
```bash
ldd install/lib/robot_core_cpp/robot_core_node | grep libstdc++
```
**最小修复思路**：不要“全清 LD_LIBRARY_PATH”，而是用干净 shell + 正确 source ROS2/overlay，确保运行时指向系统库。

### 坑 5：summary / bag 只生成了一半（常见脚本问题）
**现象**：只有 `summary.txt` 或只有 `metadata.yaml`。  
**最小定位**：看 `summary.txt` 里最后成功到哪一步；必要时检查脚本是否因为 `set -e` 提前退出。  
**建议**：关键步骤（例如 waiter）最好捕获返回码并写入 summary，而不是直接中断导致证据缺失。

### 坑 6：文档/脚本写死了绝对路径（开源读者会直接崩）
**规则**：文档叙述与产物路径必须用 repo 相对路径（`metrics/...`、`artifacts/...`）。  
**允许**：终端命令里可以出现你的真实路径（例如 `/root/ros2_ws_v05_clean`）。

