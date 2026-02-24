# failures v0.2 schema (jsonl)

每行一个 case，字段建议：

- case_id: string
- run_id: string
- ts: float
- success: bool
- responsibility: "policy_error" | "execution_error" | "system_error"
- error_code: string
- summary: short string
- refs:
  - trace: path
  - metrics: path
  - evidence_dir: path

说明：
- responsibility 必须由 orchestrator 按规则打标（不能人工“感觉”）
- refs 必须指向落盘文件，保证可追溯
