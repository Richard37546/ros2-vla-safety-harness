import argparse, json, os, glob

def read_jsonl(p):
    rows=[]
    with open(p,'r',encoding='utf-8') as f:
        for line in f:
            line=line.strip()
            if line: rows.append(json.loads(line))
    return rows

def write_jsonl(p, rows):
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p,'w',encoding='utf-8') as f:
        for r in rows:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--bridge_min", required=True)
    ap.add_argument("--sim_evalset", required=True)
    ap.add_argument("--out_manifest", required=True)
    ap.add_argument("--n_bridge", type=int, default=20)
    ap.add_argument("--n_sim", type=int, default=80)
    args=ap.parse_args()

    sim = read_jsonl(args.sim_evalset)
    if len(sim) < args.n_sim:
        raise SystemExit(f"sim too small: {len(sim)} < {args.n_sim}")

    # Bridge min: trajXX/lang.txt + image.jpg
    traj_dirs = sorted(glob.glob(os.path.join(args.bridge_min, "traj*")))
    if len(traj_dirs) < args.n_bridge:
        raise SystemExit(f"bridge too small: {len(traj_dirs)} < {args.n_bridge}")

    out=[]

    # 20% bridge：保持 run_eval 兼容（case_id/instruction/obs/meta），但额外补 Day8 口径字段
    for i, d in enumerate(traj_dirs[:args.n_bridge]):
        lang = os.path.join(d, "lang.txt")
        img  = os.path.join(d, "image.jpg")
        with open(lang, 'r', encoding='utf-8') as f:
            raw_task = f.readline().strip()

        # instruction 用安全可控的 demo 指令，避免“真实任务词”导致非法 skill（unsafe_action 风险）
        inst = "hold" if (i % 2 == 0) else "wave"

        row = {
            "case_id": f"b{i:04d}",
            "instruction": inst,
            "obs": {"t": 0.0, "joint_names": ["joint1"], "pos": [0.0], "vel": [0.0], "eff": [0.0]},
            "meta": {"source": "bridge_v2_min", "hz": 0.0, "task_text_raw": raw_task},

            # Day8 必要字段（向后兼容扩展）
            "task_text": raw_task,
            "step_id": 0,
            "state": {},

            # image 用可追踪的 ref（不塞 b64，避免 manifest 过大）
            "image_path": os.path.relpath(img, os.getcwd()),
            "origin": "bridge_v2",
        }
        out.append(row)

    # 80% sim：保持原 schema + 补 Day8 字段
    for j, r in enumerate(sim[:args.n_sim]):
        r = dict(r)
        r["origin"] = "sim"
        r.setdefault("step_id", 0)
        r.setdefault("state", {})
        # 统一补 task_text（从 instruction 来）
        if "task_text" not in r:
            r["task_text"] = r.get("instruction", "")
        out.append(r)

    write_jsonl(args.out_manifest, out)
    print(f"[OK] wrote {args.out_manifest} lines={len(out)} bridge={args.n_bridge} sim={args.n_sim}")

if __name__ == "__main__":
    main()
