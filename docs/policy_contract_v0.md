# Policy Contract v0

## 1) ObservationSpec（策略输入最小集合）
- task_text: string（任务描述，必须有）
- state_digest: object（/robot/state 的摘要，必须有：至少包含 timestamp + 关键状态字段；字段不足时允许 raw_text）
- image(optional): string or bytes reference（可选：图像路径或编码；v0 允许为空）
- history(optional): list（可选：最近N步决策摘要；v0 允许为空）

### 不允许
- 直接把整个大对象塞进 prompt（v0 只允许摘要/哈希/关键字段）

## 2) ActionSpec（只允许技能级输出）
Policy 输出必须是：
- skill_name: string
- args: dict（参数必须可 YAML/JSON 序列化）

### 严禁
- joint-level 输出（如关节角/轨迹点）
- 直接控制频率/重试/超时（这些属于 orchestrator guardrail）

## 3) DecisionTrace（每次决策必须落盘，可追溯）
每次 policy 决策都必须记录：
- run_id / case_id / step_id / timestamp
- observation_summary（task_text + state_digest hash/摘要）
- proposed_action（skill_name + args）
- rationale（理由，短文本）
- confidence（0~1）
- guardrail_events（限频/超时/重试/回退/熔断触发情况 + 代价）
- outcome（success/fail + error_code + responsibility）

## 4) Responsibility（责任归因字段）
- policy_error：policy 输出不合规/参数非法/选错技能
- execution_error：action 执行超时/技能内部失败
- system_error：/robot/state 缺失、action server 不在、环境没 source 等

