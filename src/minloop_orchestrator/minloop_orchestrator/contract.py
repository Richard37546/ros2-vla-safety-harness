from __future__ import annotations
from dataclasses import dataclass, asdict
from typing import Any, Dict, List, Optional
import time
import hashlib
import json

def _stable_hash(obj: Any) -> str:
    """Create a stable hash for dict-like content."""
    try:
        s = json.dumps(obj, sort_keys=True, ensure_ascii=False, default=str)
    except Exception:
        s = str(obj)
    return hashlib.sha256(s.encode("utf-8")).hexdigest()[:16]

@dataclass
class Observation:
    task_text: str
    state_digest: Dict[str, Any]
    image_ref: Optional[str] = None
    history: Optional[List[Dict[str, Any]]] = None

    def summary(self) -> Dict[str, Any]:
        d = asdict(self)
        # keep summary small: hash state_digest content
        d["state_hash"] = _stable_hash(self.state_digest)
        # optionally drop large fields
        return {
            "task_text": self.task_text,
            "state_hash": d["state_hash"],
            "image_ref": self.image_ref,
            "history_len": len(self.history) if self.history else 0,
        }

@dataclass
class Action:
    skill_name: str
    args: Dict[str, Any]

@dataclass
class GuardrailEvent:
    name: str  # rate_limit/timeout/retry/fallback/circuit_breaker
    triggered: bool
    detail: Dict[str, Any]

@dataclass
class DecisionTrace:
    run_id: str
    case_id: str
    step_id: int
    ts: float

    observation_summary: Dict[str, Any]
    proposed_action: Dict[str, Any]

    rationale: str
    confidence: float

    guardrail_events: List[Dict[str, Any]]

    outcome: Dict[str, Any]  # success/fail + error_code + responsibility

    def to_json(self) -> str:
        return json.dumps(asdict(self), ensure_ascii=False, sort_keys=True)

def now_ts() -> float:
    return time.time()
