import os
import torch
# ---- forced early definition (avoid NameError during uvicorn import) ----
OPENVLA_SKIP_MODEL = os.environ.get('OPENVLA_SKIP_MODEL','0') == '1'
vla = None
processor = None

from fastapi import Body
#!/usr/bin/env python3
"""
OpenVLA REST Policy Server (isolated in venv).
Endpoints:
  GET  /health
  POST /act  {instruction:str, image_b64:str, unnorm_key:str|None, do_sample:bool, seed:int|None}
Return:
  {action: [7 floats], latency_ms: int, model_id: str}
"""

import base64
import io
import os
import time
from typing import List, Optional

from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
from PIL import Image

import numpy as np

from transformers import AutoModelForVision2Seq, AutoProcessor
from transformers import BitsAndBytesConfig


# -------- Config (env overridable) --------
DEFAULT_MODEL_ID = os.getenv("OPENVLA_MODEL_ID", "openvla/openvla-7b")
DEFAULT_DEVICE = os.getenv("OPENVLA_DEVICE", "cuda" if torch.cuda.is_available() else "cpu")
DEFAULT_DTYPE = os.getenv("OPENVLA_DTYPE", "bfloat16")  # bfloat16 recommended if GPU supports

# Vicuna-style system prompt mentioned in OpenVLA model card examples (keep stable)
SYSTEM_PROMPT = (
    "A chat between a curious user and an artificial intelligence assistant. "
    "The assistant gives helpful, detailed, and polite answers to the user's questions."
)

def _get_dtype():
    if DEFAULT_DEVICE.startswith("cuda"):
        if DEFAULT_DTYPE.lower() in ("bf16", "bfloat16"):
            return torch.bfloat16
        if DEFAULT_DTYPE.lower() in ("fp16", "float16"):
            return torch.float16
    return torch.float32


# -------- Request/Response schema --------
class ActRequest(BaseModel):
    instruction: str
    image_b64: str  # base64 of image bytes (png/jpg)
    unnorm_key: Optional[str] = None
    do_sample: bool = False
    seed: Optional[int] = None


class ActResponse(BaseModel):
    action: List[float]
    latency_ms: int
    model_id: str


# -------- Load model once --------
app = FastAPI()

if not OPENVLA_SKIP_MODEL:

  processor = AutoProcessor.from_pretrained(DEFAULT_MODEL_ID, trust_remote_code=True)

bnb_config = BitsAndBytesConfig(
    load_in_4bit=True,
    bnb_4bit_quant_type='nf4',
    bnb_4bit_compute_dtype=torch.float16,
)

# ---- OpenVLA load switch (to avoid startup crash / OOM) ----
OPENVLA_SKIP_MODEL = os.environ.get('OPENVLA_SKIP_MODEL','0') == '1'
vla = None
processor = None
if not OPENVLA_SKIP_MODEL:
  model_id = os.environ.get("OPENVLA_MODEL_ID", "openvla/openvla-7b")
  if not OPENVLA_SKIP_MODEL:
    processor = AutoProcessor.from_pretrained(model_id, trust_remote_code=True)

  vla = AutoModelForVision2Seq.from_pretrained(
      model_id, trust_remote_code=True,
      device_map="auto",
      low_cpu_mem_usage=True,
      torch_dtype=torch.float16,
  )
  vla = vla.to(DEFAULT_DEVICE)
  vla.eval()
  
  
@app.get("/health")
def health():
    return {"ok": True, "model_id": DEFAULT_MODEL_ID, "device": DEFAULT_DEVICE, "dtype": str(_get_dtype())}


def _decode_image(image_b64: str) -> Image.Image:
    try:
        raw = base64.b64decode(image_b64)
        img = Image.open(io.BytesIO(raw)).convert("RGB")
        return img
    except Exception as e:
        raise HTTPException(status_code=400, detail=f"bad image_b64: {e}")


@app.post("/act", response_model=ActResponse)
def act(req: ActRequest):
    if req.seed is not None:
        torch.manual_seed(req.seed)

    img = _decode_image(req.image_b64)

    # Keep prompt format stable: "What action should the robot take to <INSTRUCTION>?"
    prompt = f"{SYSTEM_PROMPT} USER: What action should the robot take to {req.instruction}? ASSISTANT:"

    start = time.time()
    try:
        inputs = processor(prompt, img).to(DEFAULT_DEVICE, dtype=_get_dtype())
        with torch.no_grad():
            action = vla.predict_action(**inputs, unnorm_key=req.unnorm_key, do_sample=req.do_sample)

        # --- normalize OpenVLA output to Python list[7] (integration layer; keep OpenVLA standard) ---
        try:
            import numpy as np
            if isinstance(action, torch.Tensor):
                action = action.detach().float().cpu().numpy()
            if isinstance(action, np.ndarray):
                # allow (7,), (1,7), (7,1) etc.
                action = np.asarray(action)
                action = action.squeeze()
                if action.ndim != 1:
                    action = action.reshape(-1)
                action = action.tolist()
            elif isinstance(action, (tuple, list)):
                action = list(action)
        except Exception as _norm_e:
            raise RuntimeError(f"normalize_action_failed: {type(action)} err={_norm_e}")

        # after normalization, enforce length==7
        if not (isinstance(action, list) and len(action) == 7):
            try:
                import numpy as np
                shp = getattr(action, "shape", None)
            except Exception:
                shp = None
            raise RuntimeError(f"unexpected action shape after norm: type={type(action)} len={len(action) if isinstance(action, list) else 'NA'} shape={shp}")
        # --- end normalize ---
        # ensure python list
        if isinstance(action, torch.Tensor):
            action = action.detach().float().cpu().tolist()
            # normalize ndarray -> list for JSON
            if isinstance(action, np.ndarray):
                action = action.reshape(-1).tolist()
        latency_ms = int((time.time() - start) * 1000)
        if not (isinstance(action, list) and len(action) == 7):
            raise RuntimeError(f"unexpected action shape: {type(action)} len={len(action) if isinstance(action, list) else 'NA'}")
        return ActResponse(action=[float(x) for x in action], latency_ms=latency_ms, model_id=DEFAULT_MODEL_ID)
    except HTTPException:
        raise
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"model inference failed: {e}")


# -------------------------
# Contract-friendly endpoint for our eval harness
# Accepts minimal payload: {"instruction": str, "obs": dict}
# Returns skill-level ActionSpec: {"skill_name": str, "args": dict, "confidence": float}
# -------------------------
@app.post("/act_contract")
def act_contract(payload: dict = Body(...)):
    instruction = (payload.get("instruction") or payload.get("text") or payload.get("prompt") or "").strip()
    obs = payload.get("obs") or payload.get("observation") or {}
    inst = instruction.lower()

    # 最小可用映射：先让 A/B 对照跑通（后续你再接入真正 OpenVLA 输出解析）
    if "wave" in inst:
        action = {"skill_name": "wave", "args": {}, "confidence": 0.7}
    elif "move" in inst or "to" in inst:
        # 允许外部传 args（否则默认空）
        action = {"skill_name": "move_to", "args": payload.get("args", {}) or {}, "confidence": 0.6}
    else:
        action = {"skill_name": "hold", "args": {}, "confidence": 0.8}

    # 附带少量调试字段（不影响你的 orchestrator guardrail）
    action["mode"] = "contract_stub"
    action["note"] = "Use /act (native) later; /act_contract is for eval harness I/O alignment."
    return action
