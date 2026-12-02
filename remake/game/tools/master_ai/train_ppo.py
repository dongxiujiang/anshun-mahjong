"""Phase 2: Self-play PPO + Opponent Pool on RTX 5060 with Anshun net score rewards."""
from pathlib import Path
import argparse
import base64
import json
import random
import shutil
import time
import numpy as np
import torch
import torch.nn.functional as F
from torch.utils.data import DataLoader, TensorDataset

from master_net import ACTION_DIM, NET_SCALE_POINTS, STATE_DIM, MasterNet, export_bin, load_bin
from master_rollout import GodotBatchPool
from eval_paired import evaluate_vs_opponents

K_MAX = 32
FIXED_OPPONENTS = ["medium", "speed", "defense", "aggressive"]


def build_ppo_deals(num_games: int, wall_start: int, snapshot_keys: list[str], seed: int) -> list[dict]:
    rng = random.Random(seed)
    deals = []
    for i in range(num_games):
        learner_seat = i % 4
        roles = [None] * 4
        roles[learner_seat] = "master"
        for k in range(3):
            seat = (learner_seat + k + 1) % 4
            if snapshot_keys and rng.random() < 0.50:
                roles[seat] = rng.choice(snapshot_keys)
            else:
                roles[seat] = rng.choice(FIXED_OPPONENTS)
        deals.append({
            "wall_seed": wall_start + i,
            "dealer": (i // 4) % 4,
            "roles": roles,
            "rng_seed": wall_start * 41 + i,
        })
    return deals


def pack_ppo_batch(games: list[dict], gamma: float = 0.99, lam: float = 0.95):
    total = sum(
        len(g["samples"][g["roles"].index("master")])
        for g in games
    )
    states = np.zeros((total, STATE_DIM), dtype=np.float32)
    cands = np.zeros((total, K_MAX, ACTION_DIM), dtype=np.float32)
    masks = np.zeros((total, K_MAX), dtype=np.bool_)
    actions = np.zeros((total,), dtype=np.int64)
    old_logps = np.zeros((total,), dtype=np.float32)
    returns = np.zeros((total,), dtype=np.float32)
    advs = np.zeros((total,), dtype=np.float32)
    r_nets = np.zeros((total,), dtype=np.float32)
    r_readys = np.zeros((total,), dtype=np.float32)
    d_ins = np.zeros((total,), dtype=np.float32)

    idx = 0
    for g in games:
        s = g["roles"].index("master")
        traj = g["samples"][s]
        if not traj:
            continue
        r_net = float(g["deltas"][s])
        terminal_r = r_net / NET_SCALE_POINTS
        r_ready = 1.0 if int(g["ready_turns"][s]) >= 0 else 0.0
        T = len(traj)
        vs = [float(row["v"]) for row in traj]

        # GAE with 0 intermediate rewards and terminal normalized round net score.
        gae = 0.0
        ep_adv = np.zeros(T, dtype=np.float32)
        ep_ret = np.zeros(T, dtype=np.float32)
        for t in reversed(range(T)):
            next_v = 0.0 if t == T - 1 else vs[t + 1]
            rew = terminal_r if t == T - 1 else 0.0
            delta = rew + gamma * next_v - vs[t]
            gae = delta + gamma * lam * gae
            ep_adv[t] = gae
            ep_ret[t] = gae + vs[t]

        for t, row in enumerate(traj):
            k = min(int(row["k"]), K_MAX)
            a = int(row["a"])
            if a >= k:
                continue
            states[idx] = np.frombuffer(base64.b64decode(row["s"]), dtype=np.float32)
            cands[idx, :k] = np.frombuffer(base64.b64decode(row["c"]), dtype=np.float32).reshape(-1, ACTION_DIM)[:k]
            masks[idx, :k] = True
            actions[idx] = a
            old_logps[idx] = float(row["lp"])
            returns[idx] = ep_ret[t]
            advs[idx] = ep_adv[t]
            r_nets[idx] = terminal_r
            r_readys[idx] = r_ready
            d_ins[idx] = float(row.get("direct_dealin", 0))
            idx += 1

    adv_slice = advs[:idx]
    adv_mean = float(adv_slice.mean()) if idx else 0.0
    adv_std = float(adv_slice.std()) + 1e-6 if idx else 1.0
    adv_slice = (adv_slice - adv_mean) / adv_std

    return {
        "states": states[:idx],
        "cands": cands[:idx],
        "masks": masks[:idx],
        "actions": actions[:idx],
        "old_logps": old_logps[:idx],
        "returns": returns[:idx],
        "advs": adv_slice,
        "r_nets": r_nets[:idx],
        "r_readys": r_readys[:idx],
        "d_ins": d_ins[:idx],
    }


def ppo_update(
    net: MasterNet,
    sl_ref: MasterNet,
    opt: torch.optim.Optimizer,
    batch: dict,
    device: torch.device,
    epochs: int = 4,
    mb_size: int = 1024,
    clip_eps: float = 0.2,
    ent_coef: float = 0.006,
    kl_coef: float = 0.04,
) -> dict:
    ds = TensorDataset(
        torch.from_numpy(batch["states"]),
        torch.from_numpy(batch["cands"]),
        torch.from_numpy(batch["masks"]),
        torch.from_numpy(batch["actions"]),
        torch.from_numpy(batch["old_logps"]),
        torch.from_numpy(batch["returns"]),
        torch.from_numpy(batch["advs"]),
        torch.from_numpy(batch["r_nets"]),
        torch.from_numpy(batch["r_readys"]),
        torch.from_numpy(batch["d_ins"]),
    )
    loader = DataLoader(ds, batch_size=mb_size, shuffle=True, pin_memory=(device.type == "cuda"))
    net.train()
    sl_ref.eval()

    stats = {"pi_loss": 0.0, "v_loss": 0.0, "kl": 0.0, "ent": 0.0, "steps": 0}
    for _ in range(epochs):
        for st, cf, msk, act, old_lp, ret, adv, r_net, r_rdy, d_in in loader:
            st = st.to(device, non_blocking=True)
            cf = cf.to(device, non_blocking=True)
            msk = msk.to(device, non_blocking=True)
            act = act.to(device, non_blocking=True)
            old_lp = old_lp.to(device, non_blocking=True)
            ret = ret.to(device, non_blocking=True)
            adv = adv.to(device, non_blocking=True)
            r_net = r_net.to(device, non_blocking=True)
            r_rdy = r_rdy.to(device, non_blocking=True)
            d_in = d_in.to(device, non_blocking=True)

            out, v_pred = net(st, cf)
            logits = out[:, :, 0].masked_fill(~msk, -1e9)
            log_probs = F.log_softmax(logits, dim=1)
            probs = torch.exp(log_probs)
            b_ix = torch.arange(len(act), device=device)
            new_lp = log_probs[b_ix, act]

            ratio = torch.exp(torch.clamp(new_lp - old_lp, -10.0, 10.0))
            surr1 = ratio * adv
            surr2 = torch.clamp(ratio, 1.0 - clip_eps, 1.0 + clip_eps) * adv
            loss_pi = -torch.min(surr1, surr2).mean()

            ent = -(probs * torch.where(msk, log_probs, torch.zeros_like(log_probs))).sum(dim=1).mean()
            with torch.no_grad():
                ref_out, _ = sl_ref(st, cf)
                ref_logits = ref_out[:, :, 0].masked_fill(~msk, -1e9)
                ref_lp = F.log_softmax(ref_logits, dim=1)
                ref_p = torch.exp(ref_lp)
            kl = (probs * torch.where(msk, log_probs - ref_lp, torch.zeros_like(log_probs))).sum(dim=1).mean()

            chosen_out = out[b_ix, act]
            loss_v = 0.5 * F.smooth_l1_loss(v_pred, ret)
            loss_q = 0.25 * F.smooth_l1_loss(chosen_out[:, 1], r_net)
            loss_rdy = 0.15 * F.binary_cross_entropy_with_logits(chosen_out[:, 2], r_rdy)
            pos_w = torch.where(d_in > 0.5, 4.0, 1.0)
            loss_din = 0.15 * F.binary_cross_entropy_with_logits(chosen_out[:, 3], d_in, weight=pos_w)

            loss = loss_pi + loss_v + loss_q + loss_rdy + loss_din + kl_coef * kl - ent_coef * ent
            opt.zero_grad()
            loss.backward()
            torch.nn.utils.clip_grad_norm_(net.parameters(), 1.0)
            opt.step()

            stats["pi_loss"] += float(loss_pi.item())
            stats["v_loss"] += float(loss_v.item())
            stats["kl"] += float(kl.item())
            stats["ent"] += float(ent.item())
            stats["steps"] += 1

    n = max(1, stats["steps"])
    return {k: v / n for k, v in stats.items() if k != "steps"}


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--godot", required=True, type=Path)
    p.add_argument("--out", required=True, type=Path)
    p.add_argument("--sl-bin", required=True, type=Path)
    p.add_argument("--iters", type=int, default=20)
    p.add_argument("--games-per-iter", type=int, default=2000)
    p.add_argument("--workers", type=int, default=16)
    p.add_argument("--eval-walls", type=int, default=100)
    p.add_argument("--grad-walls", type=int, default=250)
    args = p.parse_args()

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    models_dir = args.out / "models"
    snaps_dir = models_dir / "snapshots"
    snaps_dir.mkdir(parents=True, exist_ok=True)

    net = load_bin(args.sl_bin, str(device))
    sl_ref = load_bin(args.sl_bin, str(device))
    for param in sl_ref.parameters():
        param.requires_grad_(False)

    opt = torch.optim.AdamW(net.parameters(), lr=2.5e-4, weight_decay=1e-4)
    current_bin = models_dir / "ppo_current.bin"
    best_bin = models_dir / "ppo_best.bin"
    hist_path = args.out / "ppo_history.json"

    snap_files: list[Path] = []
    snap_0 = snaps_dir / "snap_00.bin"
    if not snap_0.exists():
        shutil.copy2(args.sl_bin, snap_0)
    snap_files.append(snap_0)

    best_score = -1e9
    history = []
    start_iter = 1
    if hist_path.exists() and current_bin.exists():
        history = json.loads(hist_path.read_text(encoding="utf-8"))
        if history:
            start_iter = int(history[-1]["iter"]) + 1
            net = load_bin(current_bin, str(device))
            opt = torch.optim.AdamW(net.parameters(), lr=2.5e-4, weight_decay=1e-4)
            snap_files = sorted(snaps_dir.glob("snap_*.bin")) or snap_files
            eval_scores = [
                float(r["eval_vs_mixed"]["cand_net"][0])
                for r in history
                if "eval_vs_mixed" in r
            ]
            if eval_scores:
                best_score = max(eval_scores)
            print(f"Resuming PPO from iter {start_iter}/{args.iters} (best_eval={best_score:+.2f})", flush=True)
    else:
        export_bin(net, current_bin)
        shutil.copy2(current_bin, best_bin)

    pool = GodotBatchPool(args.godot, args.out / "workers_ppo", workers=args.workers)
    try:
        for it in range(start_iter, args.iters + 1):
            t0 = time.time()
            frac = 1.0 - (it - 1) / max(1, args.iters - 1)
            lr_now = 5e-5 + 2.0e-4 * frac
            for pg in opt.param_groups:
                pg["lr"] = lr_now
            # Keep temperature=1.0 so recorded old_logp exactly matches log_softmax(logits).
            temp = 1.0
            ent_coef = 0.002 + 0.008 * frac

            models_map = {"master": str(current_bin)}
            for si, sp in enumerate(snap_files[-4:]):
                models_map[f"snap_{si}"] = str(sp)
            snap_keys = [k for k in models_map if k != "master"]

            deals = build_ppo_deals(args.games_per_iter, 9300000 + it * args.games_per_iter, snap_keys, seed=5000 + it)
            games = pool.run_deals(
                deals,
                models=models_map,
                collect_samples=True,
                record_roles=["master"],
                explore=True,
                temperature=temp,
                chunk_size=12,
            )
            batch = pack_ppo_batch(games)
            upd = ppo_update(net, sl_ref, opt, batch, device, ent_coef=ent_coef)
            export_bin(net, current_bin)

            learner_nets = [float(g["deltas"][g["roles"].index("master")]) for g in games]
            learner_ready = [1 if int(g["ready_turns"][g["roles"].index("master")]) >= 0 else 0 for g in games]
            row = {
                "iter": it,
                "rollout_sec": round(time.time() - t0, 1),
                "decisions": int(len(batch["actions"])),
                "train_net": float(np.mean(learner_nets)),
                "train_ready_pct": 100.0 * float(np.mean(learner_ready)),
                **upd,
            }

            if it % 4 == 0 or it == args.iters:
                ev = evaluate_vs_opponents(pool, current_bin, 9700000, args.eval_walls, ["medium", "speed", "defense"], "medium")
                row["eval_vs_mixed"] = ev
                score = float(ev["cand_net"][0])
                diff_lo = float(ev["net_diff"][1])
                print(
                    f"[PPO {it:02d}/{args.iters}] sec={row['rollout_sec']} train_net={row['train_net']:+.2f} "
                    f"| eval_net={score:+.2f} diff={ev['net_diff'][0]:+.2f} [{diff_lo:+.2f}, {ev['net_diff'][2]:+.2f}] "
                    f"ready={ev['cand_ready_pct'][0]:.2f}% dealin={ev['cand_dealin_pct'][0]:.2f}% kl={upd['kl']:.4f}",
                    flush=True,
                )
                if score > best_score:
                    best_score = score
                    shutil.copy2(current_bin, best_bin)
                    torch.save(net.state_dict(), models_dir / "ppo_best.pt")
                    print(f"  -> New best PPO checkpoint! eval_net={best_score:+.2f}", flush=True)
                sp_next = snaps_dir / f"snap_{it:02d}.bin"
                shutil.copy2(current_bin, sp_next)
                snap_files.append(sp_next)
            else:
                print(
                    f"[PPO {it:02d}/{args.iters}] sec={row['rollout_sec']} dec={row['decisions']} "
                    f"train_net={row['train_net']:+.2f} ready={row['train_ready_pct']:.1f}% kl={upd['kl']:.4f}",
                    flush=True,
                )
            history.append(row)
            (args.out / "ppo_history.json").write_text(json.dumps(history, ensure_ascii=False, indent=2), encoding="utf-8")

        # Official graduation exam on reserved walls 4291000..4291000+grad_walls
        grad_dir = args.out / "graduation"
        grad_dir.mkdir(parents=True, exist_ok=True)
        grad_mixed = evaluate_vs_opponents(pool, best_bin, 4291000, args.grad_walls, ["medium", "speed", "defense"], "medium")
        grad_med = evaluate_vs_opponents(pool, best_bin, 4291000, args.grad_walls, ["medium", "medium", "medium"], "medium")
        grad = {"best_bin": str(best_bin), "vs_mixed": grad_mixed, "vs_medium_table": grad_med}
        (grad_dir / "results.json").write_text(json.dumps(grad, ensure_ascii=False, indent=2), encoding="utf-8")
        print("GRADUATION_RESULTS:", json.dumps(grad, ensure_ascii=False, indent=2), flush=True)
    finally:
        pool.close()


if __name__ == "__main__":
    main()
