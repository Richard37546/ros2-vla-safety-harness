from dataclasses import dataclass
from typing import Dict, Any, Protocol

@dataclass
class SkillCall:
    skill_name: str
    params_json: str = "{}"
    meta: Dict[str, Any] = None

class Policy(Protocol):
    def decide(self, context: Dict[str, Any]) -> SkillCall:
        ...
