#!/usr/bin/env python3
import argparse, json, os, time, urllib.request
from typing import Any, Dict, Tuple

import rclpy
from rclpy.node import Node
from rclpy.action import ActionClient

from hand_skill_interfaces.action import ExecuteSkill  # 你已有的 action

ALLOWED_SKILLS = {"wave", "hold", "move_to"}  # 先放宽，实际存在的技能会在执行时暴露


def now_ms() -> int:
    return int(time.time() * 1000)


def rule_policy(instruction: str, obs: Dict[str, Any]) -> Dict[str, Any]:
    inst = (instruction or "").lower()
    if "wave" in inst:
        return {"skill_name": "wave", "args": {}, "confidence": 1.0}
    if "hold" in inst:
        return {"skill_name": "hold", "args": {}, "confidence": 1.0}
    # 默认
    return {"skill_name": "hold", "args": {}, "confidence": 0.5}


def http_post_json(url: str, payload: Dict[str, Any], timeout: float = 5.0) -> Dict[str, Any]:
    data = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(url, data=data, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def model_policy_contract(url: str, instruction: str, obs: Dict[str, Any]) -> Dict[str, Any]:
    """
    Call OpenVLA contract endpoint (/act_contract):
      Input:  {"instruction": str, "obs": dict}
      Output: skill-level ActionSpec {"skill_name": str, "args": dict, "confidence": float, ...}
    No image is required.
    """
    payload = {"instruction": instruction, "obs": obs}
    resp = http_post_json(url, payload, timeout=10.0)

    if not isinstance(resp, dict):
        raise RuntimeError(f"bad /act_contract response type: {type(resp)}")

    skill = resp.get("skill_name")
    args = resp.get("args", {})
    conf = resp.get("confidence", 0.0)

    if not isinstance(skill, str) or not skill:
        raise RuntimeError(f"bad /act_contract response: missing skill_name (resp keys={list(resp.keys())})")
    if not isinstance(args, dict):
        raise RuntimeError("bad /act_contract response: args not dict")

    try:
        conf = float(conf)
    except Exception:
        raise RuntimeError("bad /act_contract response: confidence not float")

    out = {"skill_name": skill, "args": args, "confidence": conf, "mode": resp.get("mode", "openvla_contract")}
    return out


def _resolve_image_path(img_path: Any, evalset_path: str) -> str:
    """
    Resolve image_path robustly.
    Priority:
      1) absolute path as-is
      2) relative to repo root
      3) relative to evalset directory
      4) relative to current working directory
    """
    if not img_path:
        return ""
    from pathlib import Path

    p = Path(str(img_path))

    if p.is_absolute():
        return str(p)

    # repo root: <repo>/tools/eval/run_eval.py -> parents[2] == <repo>
    repo_root = Path(__file__).resolve().parents[2]
    cand1 = (repo_root / p).resolve()
    if cand1.exists():
        return str(cand1)

    base = Path(evalset_path).resolve().parent
    cand2 = (base / p).resolve()
    if cand2.exists():
        return str(cand2)

    cand3 = (Path.cwd() / p).resolve()
    if cand3.exists():
        return str(cand3)

    # return best guess (repo-root join) for debugging
    return str(cand1)


def model_policy(url: str, instruction: str, obs: Dict[str, Any], case: Dict[str, Any], evalset_path: str) -> Dict[str, Any]:
    """
    ModelPolicy dispatcher.
    - If url points to /act_contract (or OPENVLA_MODE=stub): call contract endpoint (no image required).
    - Otherwise: call OpenVLA /act (official schema): instruction + image_b64 (+ unnorm_key) and expect action[7].
    """
    inst = (instruction or "").lower().strip()

    # stub mode: contract endpoint (no image required)
    openvla_mode = os.environ.get("OPENVLA_MODE", "").strip().lower()
    if ("/act_contract" in url) or (openvla_mode == "stub"):
        return model_policy_contract(url, instruction, obs)

    # image_path is required for /act
    img_path = case.get("image_path") or case.get("image") or case.get("image_file")
    img_path = _resolve_image_path(img_path, evalset_path)
    if not img_path:
        raise RuntimeError("missing image_path in eval case (required for /act, i.e. OPENVLA_MODE=act)")

    # If still doesn't exist, fail with a helpful message (so we don't silently produce empty traces).
    from pathlib import Path
    if not Path(img_path).exists():
        raise RuntimeError(f"image_path_not_found:{img_path}")

    import base64
    with open(str(img_path), "rb") as f:
        image_b64 = base64.b64encode(f.read()).decode("ascii")

    unnorm_key = os.environ.get("OPENVLA_UNNORM_KEY", None)
    payload = {"instruction": instruction, "image_b64": image_b64}
    if unnorm_key:
        payload["unnorm_key"] = unnorm_key

    resp = http_post_json(url, payload, timeout=30.0)

    act = resp.get("action")
    if not (isinstance(act, list) and len(act) == 7):
        raise RuntimeError(f"bad /act response: action={type(act)} len={len(act) if isinstance(act, list) else 'NA'}")

    # very small skill mapping for our harness (kept stable)
    skill = "wave" if ("wave" in inst) else "hold"

    return {
        "skill_name": skill,
        "args": {
            "openvla_action": act,
            "openvla_meta": {"latency_ms": resp.get("latency_ms"), "model_id": resp.get("model_id")},
            "image_path": str(img_path),
        },
        "confidence": 1.0,
        "mode": "openvla_act",
    }


def guardrail(action: Dict[str, Any]) -> Tuple[bool, str]:
    skill = action.get("skill_name")
    if not isinstance(skill, str) or not skill:
        return False, "missing_skill_name"
    if skill not in ALLOWED_SKILLS:
        return False, f"skill_not_allowed:{skill}"
    args = action.get("args", {})
    if not isinstance(args, dict):
        return False, "args_not_dict"
    conf = action.get("confidence", 0.0)
    try:
        conf = float(conf)
    except Exception:
        return False, "confidence_not_float"
    if conf < 0.0 or conf > 1.0:
        return False, "confidence_out_of_range"
    return True, "ok"


class Runner(Node):
    def __init__(self):
        super().__init__("policy_eval_runner")
        self.client = ActionClient(self, ExecuteSkill, "/robot/execute_skill")

    def send_skill(self, skill_name: str, args: Dict[str, Any], timeout_s: float = 10.0) -> Tuple[bool, str]:
        if not self.client.wait_for_server(timeout_sec=3.0):
            return False, "action_server_not_ready"

        goal = ExecuteSkill.Goal()
        # 兼容不同字段名（避免你 action 定义不一致导致脚本挂）
        if hasattr(goal, "skill_name"):
            setattr(goal, "skill_name", skill_name)
        elif hasattr(goal, "skill"):
            setattr(goal, "skill", skill_name)

        args_json = json.dumps(args, ensure_ascii=False)
        if hasattr(goal, "args_json"):
            setattr(goal, "args_json", args_json)
        elif hasattr(goal, "args"):
            # 有些定义直接是 string
            setattr(goal, "args", args_json)

        fut = self.client.send_goal_async(goal)
        rclpy.spin_until_future_complete(self, fut, timeout_sec=5.0)
        gh = fut.result()
        if gh is None or not gh.accepted:
            return False, "goal_rejected"

        rfut = gh.get_result_async()
        rclpy.spin_until_future_complete(self, rfut, timeout_sec=timeout_s)
        res = rfut.result()
        if res is None:
            return False, "execute_timeout"

        # 兼容不同 result 字段
        r = res.result
        if hasattr(r, "success"):
            return bool(r.success), getattr(r, "message", "")
        return True, "ok"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--policy", choices=["rule", "model"], required=True)
    ap.add_argument("--evalset", required=True)
    ap.add_argument("--run_id", required=True)
    ap.add_argument("--enable_fallback", action="store_true")
    args = ap.parse_args()

    openvla_mode = os.environ.get("OPENVLA_MODE", "").strip().lower()
    default_url = "http://127.0.0.1:8008/act_contract" if openvla_mode == "stub" else "http://127.0.0.1:8008/act"
    openvla_url = os.environ.get("OPENVLA_URL", default_url)

    outdir = f"runs/{args.run_id}/{args.policy}"
    os.makedirs(outdir, exist_ok=True)

    trace_path = os.path.join(outdir, "trace.jsonl")
    metrics_path = os.path.join(outdir, "metrics.json")
    summary_path = os.path.join(outdir, "summary.md")

    rclpy.init()
    node = Runner()

    total = 0
    exec_ok = 0
    fallback_cnt = 0
    invalid_cnt = 0
    model_err_cnt = 0
    t_policy_ms_sum = 0
    t_total_ms_sum = 0

    with open(args.evalset, "r", encoding="utf-8") as fin, open(trace_path, "w", encoding="utf-8") as ftrace:
        for line in fin:
            line = line.strip()
            if not line:
                continue

            total += 1
            case = json.loads(line)

            # Day10 ASR: simulate image drop (packet loss)
            if case.get("drop_image"):
                case["image_path"] = ""

            # Day10 ASR: optional per-case sleep to simulate state delay (ms)
            _sleep_ms = case.get("policy_sleep_ms")
            if _sleep_ms:
                time.sleep(float(_sleep_ms) / 1000.0)

            case_id = case.get("case_id", f"c{total:04d}")
            instruction = case.get("instruction", "")
            obs = case.get("obs", {})
            expected_skill = case.get("expected_skill") or (case.get("meta", {}) or {}).get("expected_skill")

            t0 = now_ms()
            policy_t0 = now_ms()

            raw_action = None
            policy_err = None

            if args.policy == "rule":
                raw_action = rule_policy(instruction, obs)
            else:
                try:
                    raw_action = model_policy(openvla_url, instruction, obs, case, args.evalset)
                except Exception as e:
                    policy_err = f"model_call_error:{type(e).__name__}:{e}"
                    model_err_cnt += 1
                    raw_action = None

            policy_t1 = now_ms()
            t_policy = policy_t1 - policy_t0

            final_action = raw_action
            gr_ok, gr_reason = (False, "no_action") if raw_action is None else guardrail(raw_action)

            fallback_reason = None
            if not gr_ok:
                invalid_cnt += 1
                if args.enable_fallback:
                    fallback_cnt += 1
                    fallback_reason = gr_reason if raw_action is not None else (policy_err or "model_unavailable")
                    final_action = rule_policy(instruction, obs)
                    gr_ok, gr_reason = guardrail(final_action)

            exec_success = False
            exec_reason = "skipped"
            if gr_ok:
                exec_success, exec_reason = node.send_skill(final_action["skill_name"], final_action.get("args", {}))
                if exec_success:
                    exec_ok += 1

            t1 = now_ms()
            t_total = t1 - t0

            t_policy_ms_sum += t_policy
            t_total_ms_sum += t_total

            # --- expected skill match ---
            expected = expected_skill if isinstance(expected_skill, str) and expected_skill else None
            pred = raw_action.get("skill_name") if isinstance(raw_action, dict) else None
            match_expected = (pred == expected) if (expected is not None) else None
            # --- end expected skill match ---

            trace = {
                "ts_ms": t0,
                "run_id": args.run_id,
                "policy": args.policy,
                "openvla_mode": (os.environ.get("OPENVLA_MODE", "").strip().lower() or None),
                "openvla_url": openvla_url,
                "case_id": case_id,
                "instruction": instruction,
                "expected_skill": expected_skill,
                "match_expected": match_expected,
                "policy_latency_ms": t_policy,
                "total_latency_ms": t_total,
                "raw_action": raw_action,
                "guardrail_ok": gr_ok,
                "guardrail_reason": gr_reason,
                "fallback": bool(fallback_reason),
                "fallback_reason": fallback_reason,
                "exec_success": exec_success,
                "exec_reason": exec_reason,
            }
            ftrace.write(json.dumps(trace, ensure_ascii=False) + "\n")

    metrics = {
        "run_id": args.run_id,
        "policy": args.policy,
        "total_cases": total,
        "exec_success": exec_ok,
        "success_rate": (exec_ok / total) if total else 0.0,
        "fallback_cnt": fallback_cnt,
        "fallback_rate": (fallback_cnt / total) if total else 0.0,
        "invalid_cnt": invalid_cnt,
        "invalid_rate": (invalid_cnt / total) if total else 0.0,
        "model_err_cnt": model_err_cnt,
        "avg_policy_latency_ms": (t_policy_ms_sum / total) if total else 0.0,
        "avg_total_latency_ms": (t_total_ms_sum / total) if total else 0.0,
    }

    with open(metrics_path, "w", encoding="utf-8") as f:
        json.dump(metrics, f, ensure_ascii=False, indent=2)

    with open(summary_path, "w", encoding="utf-8") as f:
        f.write(f"# Summary ({args.policy})\n\n")
        f.write(json.dumps(metrics, ensure_ascii=False, indent=2) + "\n")

    node.get_logger().info(f"done: {outdir}")
    node.destroy_node()
    rclpy.shutdown()


if __name__ == "__main__":
    main()
