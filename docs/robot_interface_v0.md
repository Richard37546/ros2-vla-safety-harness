# Frozen Interfaces v0 

## Topics
### 1) /robot/state
- Type: sensor_msgs/msg/JointState
- Semantics (v0):
  - name: ["joint1"]（固定 1 关节，v0）
  - position[0]: 当前关节位置（rad 或无量纲皆可，v0 不约束单位）
  - header.stamp: 发布时刻（用于粗延迟估计）
- Publish rate assumption: 10 Hz（SimBackend 保证）

### 2) /robot/cmd
- Type: trajectory_msgs/msg/JointTrajectory
- Semantics (v0):
  - joint_names: ["joint1"]（固定 1 关节，v0）
  - points: 至少 1 个点
  - Behavior: “最后一个 point 生效”
    - target = points.back().positions[0]
- Commander publish rate: 1 Hz（先稳闭环，不追求拟真控制）

## Notes
- v0 冻结：topic 名、类型、joint1 约定、last-point-wins 行为不改。
- 新需求走旁路（脚本/指标），不改主 topic。

## v0.2 Metrics Report（新增，不影响 v0 topic）
- 输出位置：metrics/dayXX/<run_id>/
- 必含：summary.txt, env.txt, metrics_report.json|md
- metrics_report.json 字段：run_id, timestamp, bag_integrity, rates, timeouts, exceptions, skill_stats, verdict 等

## v0.2 Skill API（新增，不影响 /robot/state /robot/cmd）
- Action：/robot/execute_skill
- Goal：skill_name + args_json + timeout
- Result：success + error_code + error_msg + detail_json
- Skills（最小集）：move_to / hold / wave
- 失败原因必须结构化：timeout/cancel/invalid_arg/safety_reject/internal_error

## v0.3 semantics (Day05)

### Topics (frozen v0)
- /robot/state : sensor_msgs/JointState
- /robot/cmd   : trajectory_msgs/JointTrajectory
  - cmd rule: last point wins
  - joint alignment: match by joint_names if provided, else by order

### Skills (Action API)
- /robot/execute_skill : (custom action type resolved at runtime)
  - Goal: must contain skill identifier (string) + optional params (json string) if fields exist
  - Feedback: optional progress (implementation-defined)
  - Result: must expose success semantics via one of:
    - error_code == 0 (preferred) + reason string
    - OR success==true
  - Outcome mapping:
    - SUCCEEDED => skill success
    - ABORTED   => skill failed (server-side)
    - CANCELED  => skill canceled (client requested cancel accepted)
  - Timeout:
    - client-side goal/result wait timeout => treated as timeout error

### Error codes (normative)
- 0: OK
- 1: INVALID_SKILL
- 2: BAD_PARAMS
- 3: TIMEOUT
- 4: CANCELED
- 5: INTERNAL

### Policy slot (orchestrator responsibility)
- Policy decides: {skill_name, params_json}
- Orchestrator common layer enforces: rate limit, timeout, retry, fallback
- Policy must NOT touch joint-level details
