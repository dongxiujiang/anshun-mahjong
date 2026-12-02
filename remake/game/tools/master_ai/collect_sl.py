"""Collect strong teacher demonstrations in resumable 1,000-game shards and pack .npz dataset."""
from pathlib import Path
import argparse
import base64
import json
import random
import time
import numpy as np

from master_rollout import GodotBatchPool

STATE_DIM = 148
ACTION_DIM = 24
K_MAX = 32
TEACHER_POOL = ["oracle", "medium", "medium", "oracle", "speed", "defense", "aggressive"]


def build_deals(num_games: int, base_wall: int = 9200000, seed: int = 20261202) -> list[dict]:
    rng = random.Random(seed)
    deals = []
    for i in range(num_games):
        roles = [rng.choice(TEACHER_POOL) for _ in range(4)]
        deals.append({
            "wall_seed": base_wall + i,
            "dealer": i % 4,
            "roles": roles,
            "rng_seed": base_wall * 31 + i,
        })
    return deals


def pack_shard(games: list[dict], out_npz: Path) -> dict:
    total = sum(len(g["samples"][s]) for g in games for s in range(4))
    states = np.zeros((total, STATE_DIM), dtype=np.float32)
    cands = np.zeros((total, K_MAX, ACTION_DIM), dtype=np.float32)
    masks = np.zeros((total, K_MAX), dtype=np.bool_)
    actions = np.zeros((total,), dtype=np.int64)
    round_nets = np.zeros((total,), dtype=np.float32)
    reached_ready = np.zeros((total,), dtype=np.float32)
    direct_dealin = np.zeros((total,), dtype=np.float32)
    weights = np.ones((total,), dtype=np.float32)

    role_weight = {"oracle": 1.15, "medium": 1.15, "speed": 0.9, "defense": 0.9, "aggressive": 0.75}
    idx = 0
    for g in games:
        for s in range(4):
            r_net = float(g["deltas"][s])
            r_ready = 1.0 if int(g["ready_turns"][s]) >= 0 else 0.0
            rw = role_weight.get(g["roles"][s], 1.0)
            for row in g["samples"][s]:
                k = min(int(row["k"]), K_MAX)
                st = np.frombuffer(base64.b64decode(row["s"]), dtype=np.float32)
                cf = np.frombuffer(base64.b64decode(row["c"]), dtype=np.float32).reshape(-1, ACTION_DIM)[:k]
                a = int(row["a"])
                if a >= k:
                    continue
                states[idx] = st
                cands[idx, :k] = cf
                masks[idx, :k] = True
                actions[idx] = a
                round_nets[idx] = r_net
                reached_ready[idx] = r_ready
                direct_dealin[idx] = float(row.get("direct_dealin", 0))
                weights[idx] = rw
                idx += 1

    out_npz.parent.mkdir(parents=True, exist_ok=True)
    tmp = out_npz.with_suffix(".tmp.npz")
    np.savez(
        tmp,
        states=states[:idx],
        cands=cands[:idx],
        masks=masks[:idx],
        actions=actions[:idx],
        round_nets=round_nets[:idx],
        reached_ready=reached_ready[:idx],
        direct_dealin=direct_dealin[:idx],
        weights=weights[:idx],
    )
    tmp.replace(out_npz)
    return {"games": len(games), "decisions": idx, "dealin_events": int(direct_dealin[:idx].sum())}


def merge_shards(shard_paths: list[Path], out_npz: Path) -> dict:
    loaded = [np.load(p) for p in shard_paths]
    keys = ["states", "cands", "masks", "actions", "round_nets", "reached_ready", "direct_dealin", "weights"]
    merged = {k: np.concatenate([d[k] for d in loaded], axis=0) for k in keys}
    out_npz.parent.mkdir(parents=True, exist_ok=True)
    tmp = out_npz.with_suffix(".tmp.npz")
    np.savez(tmp, **merged)
    tmp.replace(out_npz)
    return {
        "shards": len(shard_paths),
        "decisions": int(len(merged["actions"])),
        "dealin_events": int(merged["direct_dealin"].sum()),
    }


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--godot", required=True, type=Path)
    p.add_argument("--out", required=True, type=Path)
    p.add_argument("--games", type=int, default=8000)
    p.add_argument("--shard-size", type=int, default=1000)
    p.add_argument("--workers", type=int, default=16)
    p.add_argument("--npz", type=Path, default=None)
    args = p.parse_args()

    out = args.out
    shards_dir = out / "sl_data" / "shards"
    shards_dir.mkdir(parents=True, exist_ok=True)
    npz_path = args.npz or (out / "sl_data" / f"teacher_{args.games}.npz")

    t0 = time.time()
    deals = build_deals(args.games)
    shard_paths = []
    missing_ranges = []
    for start in range(0, len(deals), args.shard_size):
        sp = shards_dir / f"shard_{start:05d}.npz"
        shard_paths.append(sp)
        if sp.exists() and sp.stat().st_size > 1000:
            try:
                d = np.load(sp)
                if len(d["actions"]) > 0:
                    print(f"Skipping existing shard {sp.name} ({len(d['actions'])} decisions)", flush=True)
                    continue
            except Exception:
                pass
        missing_ranges.append((start, sp))

    if missing_ranges:
        pool = GodotBatchPool(args.godot, out / "workers_sl", workers=args.workers)
        try:
            for start, sp in missing_ranges:
                chunk = deals[start : start + args.shard_size]
                res = pool.run_deals(
                    chunk,
                    models={},
                    collect_samples=True,
                    record_roles=["oracle", "medium", "speed", "defense", "aggressive"],
                    explore=False,
                    chunk_size=12,
                )
                st = pack_shard(res, sp)
                print(
                    f"Saved {sp.name}: games={st['games']} decisions={st['decisions']} "
                    f"dealin={st['dealin_events']} elapsed={time.time() - t0:.1f}s",
                    flush=True,
                )
        finally:
            pool.close()

    stats = merge_shards(shard_paths, npz_path)
    stats["games"] = args.games
    (out / "sl_data" / "stats.json").write_text(json.dumps(stats, indent=2), encoding="utf-8")
    print("Merged dataset:", json.dumps(stats), "->", npz_path, flush=True)


if __name__ == "__main__":
    main()
