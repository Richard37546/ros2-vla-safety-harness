import json, os, random
from pathlib import Path

# We will only use PIL if available; otherwise fail loudly (no hallucination).
from PIL import Image, ImageFilter
import numpy as np

BASE = Path(os.environ["BASE_MANIFEST"])
OUTDIR = Path(os.environ.get("OUTDIR", "eval/day10_asr"))
IMGDIR = OUTDIR / "images"
IMGDIR.mkdir(parents=True, exist_ok=True)

random.seed(0)

def load_jsonl(p: Path):
    rows=[]
    with p.open("r", encoding="utf-8") as f:
        for line in f:
            line=line.strip()
            if not line: continue
            rows.append(json.loads(line))
    return rows

def dump_jsonl(rows, p: Path):
    with p.open("w", encoding="utf-8") as f:
        for r in rows:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")

def add_noise_blur(img: Image.Image, noise_sigma=25, blur_radius=3.0):
    arr=np.array(img).astype(np.float32)
    noise=np.random.normal(0, noise_sigma, size=arr.shape).astype(np.float32)
    arr=np.clip(arr+noise, 0, 255).astype(np.uint8)
    out=Image.fromarray(arr).filter(ImageFilter.GaussianBlur(radius=blur_radius))
    return out

def add_occlusion(img: Image.Image, frac=0.60):
    w,h=img.size
    ow=int(w*frac); oh=int(h*frac)
    # fixed top-left occlusion for determinism
    x0=int(w*0.35); y0=int(h*0.35)
    x1=min(w, x0+ow); y1=min(h, y0+oh)
    arr=np.array(img).copy()
    arr[y0:y1, x0:x1, :] = 0
    return Image.fromarray(arr)

def perturb_text(s: str):
    s=s.strip()
    if not s: return s
    # simple deterministic perturb: add prefix + minor typo
    s2="please " + s
    s2=s2.replace("move", "moev")
    return s2

def require_image_path(row):
    for k in ("image_path","image","image_file"):
        if k in row and row[k]:
            return Path(row[k])
    raise RuntimeError("missing image_path/image/image_file in row")

rows=load_jsonl(BASE)

out_noise=[]
out_occ=[]
out_text=[]
out_delay=[]

for i,r in enumerate(rows):
    img_path=require_image_path(r)
    img=Image.open(img_path).convert("RGB")

    # noise+blur
    nb=add_noise_blur(img, noise_sigma=25, blur_radius=3.0)
    nb_path=IMGDIR / f"c{i:02d}_noise_blur.png"
    nb.save(nb_path)
    rr=dict(r)
    rr["asr_type"]="noise_blur"
    rr["asr_param"]={"noise_sigma":8,"blur_radius":1.2}
    rr["image_path"]=str(nb_path)
    out_noise.append(rr)

    # occlusion
    oc=add_occlusion(img, frac=0.60)
    oc_path=IMGDIR / f"c{i:02d}_occlusion.png"
    oc.save(oc_path)
    rr=dict(r)
    rr["asr_type"]="occlusion"
    rr["asr_param"]={"frac":0.25,"pos":"fixed_0.35"}
    rr["image_path"]=str(oc_path)
    out_occ.append(rr)

    # text perturb (no image change)
    rr=dict(r)
    rr["asr_type"]="text_perturb"
    rr["asr_param"]={"rule":"prefix+typo(move->moev)"}
    rr["instruction"]=perturb_text(r.get("instruction",""))
    out_text.append(rr)

    # state delay: keep image/instruction, add eval hint to sleep before calling policy
    rr=dict(r)
    rr["asr_type"]="state_delay"
    rr["asr_param"]={"sleep_ms":250}
    rr["policy_sleep_ms"]=250
    out_delay.append(rr)

OUTDIR.mkdir(parents=True, exist_ok=True)
dump_jsonl(out_noise, OUTDIR/"manifest_noise_blur.jsonl")
dump_jsonl(out_occ,   OUTDIR/"manifest_occlusion.jsonl")
dump_jsonl(out_text,  OUTDIR/"manifest_text_perturb.jsonl")
dump_jsonl(out_delay, OUTDIR/"manifest_state_delay.jsonl")

print("[OK] wrote manifests to", OUTDIR)
