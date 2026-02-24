# Day03 执行记录（PASS）

## 1. 北极星对齐
- 目标：回归脚本稳定 PASS，产出 bag + metrics + env 证据，避免“能跑但不可复现”。

## 2. 门禁（Gates）
- build+test：tools/day03/colcon_build_test.sh（PASS）
- regression：tools/day03/run_regression.sh（PASS）
- 证据：
  - artifacts/day03/<run_id>/bag_day03/metadata.yaml（存在）
  - metrics/day03/<run_id>/summary.txt（PASS）
  - metrics/day03/<run_id>/env.txt（环境证据）

## 3. 关键命令（原样粘贴）
- <你当天 colcon / run_regression 的完整命令与输出摘要>

## 4. Postmortem：回归最容易卡的点（必写原因 + 解决）
### 4.1 QoS / topic echo 假阳性
- 症状：ros2 topic echo 看似有数据，但真实订阅门禁收不到
- 根因：daemon 缓存、QoS 不匹配
- 修复：ROS2CLI_NO_DAEMON=1；门禁用 rclpy 真收 1 条消息

### 4.2 overlay / conda 污染
- 症状：colcon / cmake 找错 Python 或找错包
- 修复：脚本内移除 /root/miniconda3/bin；unset 环境变量；强制 /usr/bin/python3

### 4.3 rosbag 收尾不完整
- 症状：*.db3 有但缺 metadata.yaml
- 修复：PID 精准 SIGINT + wait + 轮询 metadata.yaml；缺失视为失败

## 5. 结论
- Day03 通过的“工程化防坑策略”已固化在脚本中，可复用到 Day04。

