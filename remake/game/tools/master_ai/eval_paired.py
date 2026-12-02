"""Paired-wall evaluation with 4-seat rotation and wall-clustered 95% bootstrap CI."""
from pathlib import Path
import argparse
import json
import math
import numpy as np

from master_rollout import GodotBatchPool

MIXED_TRIO = ["medium", "speed", "defense"]


def bootstrap_ci(values: np.ndarray, reps: int = 2000, seed: int = 20261202):
    arr = np.asarray(values, dtype=np.float64)
    if len(arr) == 0:
        return [0.0, 0.0, 0.0]
    mean = float(arr.mean())
    if len(arr) == 1:
        return [mean, mean, mean]
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, len(arr), size=(reps, len(arr)))
    means = arr[idx].mean(axis=1)
    lo, hi = np.percentile(means, [2.5, 97.5])
    return [mean, float(lo), float(hi)]


def summarize_paired(
    cand_games: list[dict],
    ref_games: list[dict],
    num_walls: int,
    cand_role: str = "master",
    ref_role: str = "medium",
) -> dict:
    # 4 rotated seats per wall: index g = wall_idx * 4 + rot
    assert len(cand_games) == num_walls * 4 and len(ref_games) == num_walls * 4

    def extract_seat_stats(games, target_role):
        wall_nets = np.zeros(num_walls, dtype=np.float64)
        wall_ready = np.zeros(num_walls, dtype=np.float64)
        wall_wins = np.zeros(num_walls, dtype=np.float64)
        wall_dealin = np.zeros(num_walls, dtype=np.float64)
        ready_turns = []
        for gi, g in enumerate(games):
            w = gi // 4
            s = g["roles"].index(target_role)
            wall_nets[w] += float(g["deltas"][s]) / 4.0
            rt = int(g["ready_turns"][s])
            if rt >= 0:
                wall_ready[w] += 0.25
                ready_turns.append(rt)
            wall_wins[w] += float(g["wins"][s]) / 4.0
            wall_dealin[w] += float(g["dealt_in"][s]) / 4.0
        return wall_nets, wall_ready, wall_wins, wall_dealin, ready_turns

    cn, cr, cw, cd, crt = extract_seat_stats(cand_games, cand_role)
    rn, rr, rw, rd, rrt = extract_seat_stats(ref_games, ref_role)

    return {
        "walls": num_walls,
        "games_per_arm": num_walls * 4,
        "cand_net": bootstrap_ci(cn),
        "ref_net": bootstrap_ci(rn),
        "net_diff": bootstrap_ci(cn - rn),
        "cand_ready_pct": bootstrap_ci(cr * 100.0),
        "ref_ready_pct": bootstrap_ci(rr * 100.0),
        "ready_diff_pp": bootstrap_ci((cr - rr) * 100.0),
        "cand_win_pct": bootstrap_ci(cw * 100.0),
        "ref_win_pct": bootstrap_ci(rw * 100.0),
        "cand_dealin_pct": bootstrap_ci(cd * 100.0),
        "ref_dealin_pct": bootstrap_ci(rd * 100.0),
        "cand_first_ready_turn": float(np.mean(crt)) if crt else None,
        "ref_first_ready_turn": float(np.mean(rrt)) if rrt else None,
    }


def evaluate_vs_opponents(
    pool: GodotBatchPool,
    cand_model: Path,
    base_wall: int,
    num_walls: int,
    opponents: list[str] | None = None,
    ref_role: str = "medium",
) -> dict:
    opp = opponents or MIXED_TRIO
    cand_deals = []
    ref_deals = []
    for w in range(num_walls):
        wall_seed = base_wall + w
        rot_opp = [opp[(w + i) % len(opp)] for i in range(3)]
        for rot in range(4):
            dealer = rot % 4
            c_roles = [None] * 4
            r_roles = [None] * 4
            c_roles[rot] = "master"
            r_roles[rot] = ref_role if ref_role != "medium" else "medium_ref"
            for k in range(3):
                seat = (rot + k + 1) % 4
                c_roles[seat] = rot_opp[k]
                r_roles[seat] = rot_opp[k]
            # Normalize ref_role slot when ref plays against medium etc.
            cand_deals.append({"wall_seed": wall_seed, "dealer": dealer, "roles": c_roles, "rng_seed": wall_seed * 17 + rot})
            r_roles_clean = [ref_role if x == "medium_ref" else x for x in r_roles]
            ref_deals.append({"wall_seed": wall_seed, "dealer": dealer, "roles": r_roles_clean, "rng_seed": wall_seed * 17 + rot})

    # Notice: for reference deals, if seat rot is ref_role and another seat is also ref_role,
    # track seat rot specifically by running ref in seat `rot` cleanly!
    cand_games = pool.run_deals(cand_deals, {"master": str(cand_model)}, collect_samples=False, explore=False, chunk_size=16)
    ref_games = pool.run_deals(ref_deals, {}, collect_samples=False, explore=False, chunk_size=16)

    wall_nets_c = np.zeros(num_walls, dtype=np.float64)
    wall_nets_r = np.zeros(num_walls, dtype=np.float64)
    wall_ready_c = np.zeros(num_walls, dtype=np.float64)
    wall_ready_r = np.zeros(num_walls, dtype=np.float64)
    wall_win_c = np.zeros(num_walls, dtype=np.float64)
    wall_win_r = np.zeros(num_walls, dtype=np.float64)
    wall_dealin_c = np.zeros(num_walls, dtype=np.float64)
    wall_dealin_r = np.zeros(num_walls, dtype=np.float64)
    crt, rrt = [], []

    for gi in range(num_walls * 4):
        w = gi // 4
        seat = gi % 4
        gc = cand_games[gi]
        gr = ref_games[gi]
        wall_nets_c[w] += float(gc["deltas"][seat]) / 4.0
        wall_nets_r[w] += float(gr["deltas"][seat]) / 4.0
        if int(gc["ready_turns"][seat]) >= 0:
            wall_ready_c[w] += 0.25
            crt.append(int(gc["ready_turns"][seat]))
        if int(gr["ready_turns"][seat]) >= 0:
            wall_ready_r[w] += 0.25
            rrt.append(int(gr["ready_turns"][seat]))
        wall_win_c[w] += float(gc["wins"][seat]) / 4.0
        wall_win_r[w] += float(gr["wins"][seat]) / 4.0
        wall_dealin_c[w] += float(gc["dealt_in"][seat]) / 4.0
        wall_dealin_r[w] += float(gr["dealt_in"][seat]) / 4.0

    return {
        "walls": num_walls,
        "games_per_arm": num_walls * 4,
        "opponents": opp,
        "ref_role": ref_role,
        "cand_net": bootstrap_ci(wall_nets_c),
        "ref_net": bootstrap_ci(wall_nets_r),
        "net_diff": bootstrap_ci(wall_nets_c - wall_nets_r),
        "cand_ready_pct": bootstrap_ci(wall_ready_c * 100.0),
        "ref_ready_pct": bootstrap_ci(wall_ready_r * 100.0),
        "ready_diff_pp": bootstrap_ci((wall_ready_c - wall_ready_r) * 100.0),
        "cand_win_pct": bootstrap_ci(wall_win_c * 100.0),
        "ref_win_pct": bootstrap_ci(wall_win_r * 100.0),
        "cand_dealin_pct": bootstrap_ci(wall_dealin_c * 100.0),
        "ref_dealin_pct": bootstrap_ci(wall_dealin_r * 100.0),
        "cand_first_ready_turn": float(np.mean(crt)) if crt else None,
        "ref_first_ready_turn": float(np.mean(rrt)) if rrt else None,
    }


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--godot", required=True, type=Path)
    p.add_argument("--model", required=True, type=Path)
    p.add_argument("--work-dir", required=True, type=Path)
    p.add_argument("--base-wall", type=int, default=9700000)
    p.add_argument("--walls", type=int, default=100)
    p.add_argument("--workers", type=int, default=16)
    args = p.parse_args()

    pool = GodotBatchPool(args.godot, args.work_dir / "eval_tmp", workers=args.workers)
    try:
        vs_mixed = evaluate_vs_opponents(pool, args.model, args.base_wall, args.walls, ["medium", "speed", "defense"], "medium")
        vs_med3 = evaluate_vs_opponents(pool, args.model, args.base_wall, args.walls, ["medium", "medium", "medium"], "medium")
        out = {"vs_mixed": vs_mixed, "vs_medium_table": vs_med3}
        print(json.dumps(out, ensure_ascii=False, indent=2))
    finally:
        pool.close()


if __name__ == "__main__":
    main()
