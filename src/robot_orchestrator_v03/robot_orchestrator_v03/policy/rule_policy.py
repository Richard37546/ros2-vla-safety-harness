from typing import Dict, Any
from .base import SkillCall

class RulePolicy:
    """
    Rule baseline: purely config-driven (no hidden logic).
    Returns (skill_name, params_json) resolved by CLI.
    """
    def __init__(self, resolved_skill_name: str, resolved_params_json: str):
        self._skill_name = resolved_skill_name
        self._params_json = resolved_params_json

    def decide(self, context: Dict[str, Any]) -> SkillCall:
        return SkillCall(skill_name=self._skill_name, params_json=self._params_json, meta={"policy": "rule"})
