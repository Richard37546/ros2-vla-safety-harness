from __future__ import annotations
from dataclasses import dataclass
from typing import Callable, Optional, Any, Dict, Tuple
import time

@dataclass
class GuardrailConfig:
    rate_hz: float = 2.0
    timeout_sec: float = 5.0
    max_retries: int = 1
    circuit_break_fail_n: int = 3

class CircuitBreaker:
    def __init__(self, fail_n: int):
        self.fail_n = fail_n
        self.consecutive_fails = 0
        self.opened = False

    def record(self, success: bool):
        if success:
            self.consecutive_fails = 0
            self.opened = False
        else:
            self.consecutive_fails += 1
            if self.consecutive_fails >= self.fail_n:
                self.opened = True

class RateLimiter:
    def __init__(self, rate_hz: float):
        self.min_interval = 1.0 / max(rate_hz, 1e-6)
        self._last = 0.0

    def allow(self) -> Tuple[bool, float]:
        now = time.time()
        dt = now - self._last
        if dt >= self.min_interval:
            self._last = now
            return True, 0.0
        sleep_s = self.min_interval - dt
        return False, sleep_s

def with_guardrails(
    fn_execute: Callable[[], Tuple[bool, str, Dict[str, Any]]],
    cfg: GuardrailConfig,
    breaker: CircuitBreaker,
    rate_limiter: RateLimiter,
    fallback: Optional[Callable[[], Tuple[bool, str, Dict[str, Any]]]] = None,
) -> Tuple[bool, str, Dict[str, Any], Dict[str, Any]]:
    """
    Returns:
      success, error_code, extra, guardrail_info
    guardrail_info includes rate_limit/timeout/retry/fallback/circuit_breaker info.
    """
    g = {
        "rate_limit": {"triggered": False, "sleep_sec": 0.0},
        "retry": {"attempts": 0},
        "fallback": {"used": False},
        "circuit_breaker": {"opened": breaker.opened, "fails": breaker.consecutive_fails},
    }

    # circuit breaker: if opened, go fallback immediately
    if breaker.opened:
        if fallback is None:
            return False, "CIRCUIT_OPEN_NO_FALLBACK", {}, g
        g["fallback"]["used"] = True
        ok, ec, extra = fallback()
        breaker.record(ok)
        g["circuit_breaker"] = {"opened": breaker.opened, "fails": breaker.consecutive_fails}
        return ok, ec, extra, g

    # rate limit: sleep if needed
    allow, sleep_s = rate_limiter.allow()
    if not allow:
        g["rate_limit"]["triggered"] = True
        g["rate_limit"]["sleep_sec"] = sleep_s
        time.sleep(sleep_s)

    # retry loop
    last_extra: Dict[str, Any] = {}
    for attempt in range(cfg.max_retries + 1):
        g["retry"]["attempts"] = attempt + 1
        ok, ec, extra = fn_execute()
        last_extra = extra
        if ok:
            breaker.record(True)
            g["circuit_breaker"] = {"opened": breaker.opened, "fails": breaker.consecutive_fails}
            return True, ec, extra, g
        # fail
        breaker.record(False)
        if attempt < cfg.max_retries:
            time.sleep(0.2)

    # if still fail, fallback
    if fallback is not None:
        g["fallback"]["used"] = True
        ok2, ec2, extra2 = fallback()
        breaker.record(ok2)
        g["circuit_breaker"] = {"opened": breaker.opened, "fails": breaker.consecutive_fails}
        return ok2, ec2, extra2, g

    g["circuit_breaker"] = {"opened": breaker.opened, "fails": breaker.consecutive_fails}
    return False, ec, last_extra, g
