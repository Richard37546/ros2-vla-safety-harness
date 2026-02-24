from typing import Dict, Any
from .base import SkillCall

class ModelPolicy:
    """
    Placeholder for Day7 OpenVLA slot-in.
    Must exist today; must NOT touch joint-level details.
    """
    def decide(self, context: Dict[str, Any]) -> SkillCall:
        raise NotImplementedError("ModelPolicy placeholder: no model connected yet (expected on Day7).")
