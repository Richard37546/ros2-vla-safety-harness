# Day06

## Objective
v0.4 最小回归闭环：三进程门禁 + 契约测试 + trace/metrics/summary 落盘；并生成 failures v0.2 与 day06 记录。

## One-command
```bash
cd /root/ros2_ws_real
./hand_run day06_full
```

## Latest run
- RUN_ID: day06_20260208_232826_5
- artifacts dir: metrics/day06/day06_20260208_232826_5/
  - trace.jsonl
  - metrics_report_v04.json
  - summary_v04.json
  - cases/*/evidence/*

## Hard rules (防复发)
- install 是 merged layout：build 必须带 --merge-install
- Python 必须用系统 /usr/bin/python3（避免 conda 抢 rclpy）
- /robot/state 取一条消息用 `ros2 topic echo /robot/state --once`

## Failures v0.2
- file: failures/failures_v0_2.jsonl
- 本脚本已追加 >= 10 case，且 >= 5 条带 responsibility=policy_error（可审计归因样例）
