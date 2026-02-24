Day7 简介（Gate2：OpenVLA slot-in）

Day7 的目标是把 OpenVLA 以 ModelPolicy 插槽接入现有 ROS2 控制系统：保持 Policy Contract v0 不变，实现 “可调用、可追溯、可对照评测、可回退” 的最小闭环。Day7 不做训练/微调，仅完成推理接入与 AB 对照评测（RulePolicy vs ModelPolicy），并将 trace/metrics/summary 与 failures 统一落盘，保证后续可复现与可回归。

Day7 我们做了什么（交付点）

依赖隔离：OpenVLA 推理放在独立 venv + 独立进程（FastAPI/uvicorn），避免污染 ROS2 工程。

OpenVLA Server：提供 /health 与 action 端点，输出技能级 ActionSpec（skill_name + args），并支持超时/非法输出触发 fallback。

AB 对照评测：同一 evalset 输入，分别跑 rule/model 两套 policy，输出 runs/<RUN_ID>/ab_report.md 与完整 trace/metrics。

失败库升级：追加模型接入相关 failure case（含归因与复现证据链）。

一键入口：将“清环境/起服务/gate/评测/落盘/收尾”固化为单命令，防止几周后重启需要翻聊天。

Day7 一键操作（推荐）

只需一条命令即可完成：起服务 → gate → openvla_server → AB → 落盘 → 收尾

cd /root/ros2_ws_real
./hand_day07


运行结束后会打印最新报告路径：

runs/<RUN_ID>/ab_report.md

Day7 手动操作（需要拆分时用）
cd /root/ros2_ws_real
source /opt/ros/humble/setup.bash
source install/setup.bash

# 1) 起基础服务（sim_backend + skill_server）
./hand_run up

# 2) 清 lock（避免重复运行）
rm -f artifacts/day07/day07_full.lock

# 3) 运行 Day7 全流程
./hand_run day07_full

# 4) 关闭服务
./hand_run down

快速自检（3 条命令定位 80% 问题）
# state 是否存在
ros2 topic echo /robot/state --once

# openvla_server 是否健康
curl -s http://127.0.0.1:8008/health || true

# 关键日志尾部
tail -n 60 /tmp/openvla_server.log

已固化的防复发规则

禁止 conda 污染 ROS2：ROS2 相关脚本统一用系统 Python 与正确 source。

强制离线加载模型：优先本地 snapshot + offline 变量，避免 HF 网络抖动。

自动修复 URL 污染（http>）：防止 URLError unknown url type 复发。

lock 防重入：避免重复跑 day07_full 导致 run 混乱。