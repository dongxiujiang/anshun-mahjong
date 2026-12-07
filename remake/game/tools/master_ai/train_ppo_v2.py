"""Phase 2 (Pro v2): Paired-wall duplicate control-variate league PPO + rolling KL trust region."""
from pathlib import Path
import argparse
import base64
import ctypes
import json
import os
import random
import shutil
import time
import numpy as np
import torch
import torch.nn.functional as F
from torch.utils.data import DataLoader, TensorDataset

from master_net import ACTION_DIM_V2, NET_SCALE_POINTS, STATE_DIM_V2, MasterNet, export_bin, load_bin
from master_rollout import GodotBatchPool
from eval_paired import evaluate_vs_opponents

K_MAX = 32
FIXED_OPPONENTS = ["medium", "speed", "defense", "aggressive"]
PAIR_STYLE_OPPONENTS = ["medium", "speed", "speed", "defense", "aggressive"]


def build_league_deals(
    num_games: int,
    wall_start: int,
    snapshot_keys: list[str],
    seed: int,
) -> list[dict]:
    """Build 4-seat rotated deals per wall across 1v3 master_v1, 2v2 league self-play, and 2v2 style tables."""
    rng = random.Random(seed)
    num_walls = max(1, num_games // 4)
    deals = []
    for w in range(num_walls):
        wall_seed = wall_start + w
        bucket = w % 20
        for rot in range(4):
            dealer = rot % 4
            roles = [None] * 4
            if bucket < 8:
                roles[rot] = "pro"
                for k in range(1, 4):
                    roles[(rot + k) % 4] = "master_v1"
            elif bucket < 15:
                roles[rot] = "pro"
                roles[(rot + 2) % 4] = "pro"
                pool_cands = (snapshot_keys + ["master_v1"]) if snapshot_keys else ["master_v1"]
                roles[(rot + 1) % 4] = rng.choice(pool_cands)
                roles[(rot + 3) % 4] = rng.choice(pool_cands)
            else:
                roles[rot] = "pro"
                roles[(rot + 2) % 4] = "pro"
                roles[(rot + 1) % 4] = rng.choice(FIXED_OPPONENTS)
                roles[(rot + 3) % 4] = rng.choice(FIXED_OPPONENTS)
            deals.append({
                "wall_seed": wall_seed,
                "dealer": dealer,
                "roles": roles,
                "rng_seed": wall_seed * 41 + rot,
            })
    return deals


def build_paired_league_deals(
    num_games: int,
    wall_start: int,
    snapshot_keys: list[str],
    seed: int,
) -> list[dict]:
    """Build exact duplicate-wall paired league deals for unbiased control-variate advantage reduction."""
    rng = random.Random(seed)
    deals = []
    w = 0
    while len(deals) < num_games:
        wall_seed = wall_start + w
        dealer = w % 4
        bucket = w % 10
        base_rng = wall_seed * 41
        if bucket < 5:
            # 50%: 1x pro vs 3x master_v1 with exact all-master_v1 reference table
            deals.append({
                "wall_seed": wall_seed,
                "dealer": dealer,
                "roles": ["master_v1", "master_v1", "master_v1", "master_v1"],
                "rng_seed": base_rng,
                "pair_id": w,
                "pair_arm": "ref",
            })
            for rot in range(4):
                roles = ["master_v1"] * 4
                roles[rot] = "pro"
                deals.append({
                    "wall_seed": wall_seed,
                    "dealer": dealer,
                    "roles": roles,
                    "rng_seed": base_rng + rot,
                    "pair_id": w,
                    "pair_arm": "cand",
                })
        elif bucket < 8:
            # 30%: 2v2 duplicate league self-play (opposite seats swapped between Deal A and Deal B)
            pool_cands = (snapshot_keys + ["master_v1"]) if snapshot_keys else ["master_v1"]
            o1 = rng.choice(pool_cands)
            o2 = rng.choice(pool_cands)
            deals.append({
                "wall_seed": wall_seed,
                "dealer": dealer,
                "roles": ["pro", o1, "pro", o2],
                "rng_seed": base_rng,
                "pair_id": w,
                "pair_arm": "dup_a",
            })
            deals.append({
                "wall_seed": wall_seed,
                "dealer": dealer,
                "roles": [o1, "pro", o2, "pro"],
                "rng_seed": base_rng,
                "pair_id": w,
                "pair_arm": "dup_b",
            })
        else:
            # 20%: 2v2 duplicate vs classic heuristic styles (heavy speed/medium/defense/aggressive)
            o1 = rng.choice(PAIR_STYLE_OPPONENTS)
            o2 = rng.choice(PAIR_STYLE_OPPONENTS)
            deals.append({
                "wall_seed": wall_seed,
                "dealer": dealer,
                "roles": ["pro", o1, "pro", o2],
                "rng_seed": base_rng,
                "pair_id": w,
                "pair_arm": "dup_a",
            })
            deals.append({
                "wall_seed": wall_seed,
                "dealer": dealer,
                "roles": [o1, "pro", o2, "pro"],
                "rng_seed": base_rng,
                "pair_id": w,
                "pair_arm": "dup_b",
            })
        w += 1
    return deals


def pack_ppo_v2_batch(
    games: list[dict],
    gamma: float = 0.99,
    lam: float = 0.95,
    use_paired_cv: bool = False,
    direct_dealin_penalty: float = 0.0,
    win_bonus: float = 0.0,
    compact: bool = False,
    action_dim: int = ACTION_DIM_V2,
):
    ref_delta: dict[tuple[int, int], float] = {}
    if use_paired_cv:
        for g in games:
            if "pair_id" not in g:
                continue
            pid = int(g["pair_id"])
            arm = str(g.get("pair_arm", ""))
            if arm == "ref":
                for s in range(4):
                    ref_delta[(pid, s)] = float(g["deltas"][s])
            elif arm in ("dup_a", "dup_b"):
                for s in range(4):
                    if g["roles"][s] != "pro":
                        ref_delta[(pid, s)] = float(g["deltas"][s])

    trajectories = [
        g["samples"][s]
        for g in games
        for s in range(4)
        if g["roles"][s] == "pro"
    ]
    total = sum(map(len, trajectories))
    width = max(row["k"] for traj in trajectories for row in traj) if compact else K_MAX
    states = np.zeros((total, STATE_DIM_V2), dtype=np.float32)
    cands = np.zeros((total, width, action_dim), dtype=np.float32)
    masks = np.zeros((total, width), dtype=np.bool_)
    actions = np.zeros((total,), dtype=np.int64)
    old_logps = np.zeros((total,), dtype=np.float32)
    returns = np.zeros((total,), dtype=np.float32)
    advs = np.zeros((total,), dtype=np.float32)
    r_nets = np.zeros((total,), dtype=np.float32)
    r_readys = np.zeros((total,), dtype=np.float32)
    d_ins = np.zeros((total,), dtype=np.float32)
    z_shocks = np.zeros((total,), dtype=np.float32)
    has_cv = np.zeros((total,), dtype=np.bool_)

    learner_nets = []
    learner_readys = []
    paired_diffs = []
    idx = 0
    for g in games:
        has_pair = use_paired_cv and ("pair_id" in g)
        pid = int(g["pair_id"]) if has_pair else -1
        for s in range(4):
            if g["roles"][s] != "pro":
                continue
            r_net = float(g["deltas"][s])
            r_ready = 1.0 if int(g["ready_turns"][s]) >= 0 else 0.0
            learner_nets.append(r_net)
            learner_readys.append(r_ready)

            matched_ref = has_pair and ((pid, s) in ref_delta)
            if matched_ref:
                paired_diffs.append(r_net - ref_delta[(pid, s)])

            traj = g["samples"][s]
            if not traj:
                continue
            terminal_r = r_net / NET_SCALE_POINTS
            win_reward = win_bonus * float(g["wins"][s]) if win_bonus else 0.0
            T = len(traj)
            vs = [float(row["v"]) for row in traj]
            z_shock = (ref_delta[(pid, s)] / NET_SCALE_POINTS - vs[0]) if matched_ref else 0.0

            gae = 0.0
            ep_adv = np.zeros(T, dtype=np.float32)
            ep_ret = np.zeros(T, dtype=np.float32)
            for t in reversed(range(T)):
                next_v = 0.0 if t == T - 1 else vs[t + 1]
                rew = terminal_r + win_reward if t == T - 1 else 0.0
                rew -= direct_dealin_penalty * float(traj[t].get("direct_dealin", 0))
                delta = rew + gamma * next_v - vs[t]
                gae = delta + gamma * lam * gae
                ep_adv[t] = gae
                ep_ret[t] = gae + vs[t]

            for t, row in enumerate(traj):
                k = min(int(row["k"]), width)
                a = int(row["a"])
                if a >= k:
                    continue
                states[idx] = np.frombuffer(base64.b64decode(row["s"]), dtype=np.float32)
                cands[idx, :k] = np.frombuffer(base64.b64decode(row["c"]), dtype=np.float32).reshape(-1, action_dim)[:k]
                masks[idx, :k] = True
                actions[idx] = a
                old_logps[idx] = float(row["lp"])
                returns[idx] = ep_ret[t]
                advs[idx] = ep_adv[t]
                r_nets[idx] = terminal_r
                r_readys[idx] = r_ready
                d_ins[idx] = float(row.get("direct_dealin", 0))
                z_shocks[idx] = z_shock
                has_cv[idx] = matched_ref
                idx += 1

    adv_raw = advs[:idx]
    has_cv_s = has_cv[:idx]
    z_s = z_shocks[:idx]
    cv_coef = 0.0
    cv_var_red_pct = 0.0

    if use_paired_cv and idx > 0 and int(has_cv_s.sum()) >= 8:
        raw_cv = adv_raw[has_cv_s]
        zs = z_s[has_cv_s]
        var_z = float(np.var(zs))
        cov_az = float(np.cov(raw_cv, zs)[0, 1]) if len(zs) > 1 else 0.0
        cv_coef = float(np.clip(cov_az / (var_z + 1e-6), 0.0, 1.0))
        adv_cv = adv_raw.copy()
        adv_cv[has_cv_s] = raw_cv - cv_coef * zs
        var_raw = max(1e-9, float(np.var(adv_raw)))
        var_new = float(np.var(adv_cv))
        cv_var_red_pct = 100.0 * (1.0 - var_new / var_raw)
        adv_work = adv_cv
    else:
        adv_work = adv_raw

    adv_mean = float(adv_work.mean()) if idx else 0.0
    adv_std = float(adv_work.std()) + 1e-6 if idx else 1.0
    adv_norm = (adv_work - adv_mean) / adv_std

    batch = {
        "states": states[:idx],
        "cands": cands[:idx],
        "masks": masks[:idx],
        "actions": actions[:idx],
        "old_logps": old_logps[:idx],
        "returns": returns[:idx],
        "advs": adv_norm,
        "r_nets": r_nets[:idx],
        "r_readys": r_readys[:idx],
        "d_ins": d_ins[:idx],
    }
    metrics = {
        "train_net": float(np.mean(learner_nets)) if learner_nets else 0.0,
        "train_ready_pct": 100.0 * float(np.mean(learner_readys)) if learner_readys else 0.0,
        "cv_coef": cv_coef,
        "cv_var_red_pct": cv_var_red_pct,
        "paired_net_diff": float(np.mean(paired_diffs)) if paired_diffs else 0.0,
    }
    return batch, metrics


def ppo_update_v2(
    net: MasterNet,
    anchor_net: MasterNet,
    opt: torch.optim.Optimizer,
    batch: dict,
    device: torch.device,
    epochs: int = 4,
    mb_size: int = 1024,
    clip_eps: float = 0.2,
    ent_coef: float = 0.005,
    kl_coef: float = 0.012,
    logit_l2_coef: float = 0.0,
    match_rollout: bool = False,
    train_temp: float | None = None,
    relative_scale_coef: float = 0.0,
    dealin_pos_weight: float = 5.0,
) -> dict:
    assert train_temp is None or (train_temp >= 0.05 and match_rollout)
    temperature = train_temp if train_temp is not None else 1.0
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
    anchor_net.eval()

    stats = {"pi_loss": 0.0, "v_loss": 0.0, "kl": 0.0, "ent": 0.0, "steps": 0}
    if logit_l2_coef:
        stats["logit_l2"] = 0.0
    if relative_scale_coef:
        stats.update(logit_l2=0.0, reference_logit_l2=0.0)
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
            if match_rollout:
                logits = rollout_logits(logits, msk, temperature)
            log_probs = F.log_softmax(logits, dim=1)
            probs = torch.exp(log_probs)
            b_ix = torch.arange(len(act), device=device)
            new_lp = log_probs[b_ix, act]
            if match_rollout and not stats["steps"]:
                assert float((new_lp - old_lp).abs().max()) < 1e-3, "Rollout policy differs from the PPO policy"

            log_ratio = new_lp - old_lp
            ratio = torch.exp(log_ratio if train_temp is not None else log_ratio.clamp(-10.0, 10.0))
            surr1 = ratio * adv
            surr2 = torch.clamp(ratio, 1.0 - clip_eps, 1.0 + clip_eps) * adv
            loss_pi = -torch.min(surr1, surr2).mean()

            ent = -(probs * torch.where(msk, log_probs, torch.zeros_like(log_probs))).sum(dim=1).mean()
            with torch.no_grad():
                ref_out, _ = anchor_net(st, cf)
                ref_logits = ref_out[:, :, 0].masked_fill(~msk, -1e9)
                if match_rollout:
                    ref_logits = rollout_logits(ref_logits, msk, temperature)
                ref_lp = F.log_softmax(ref_logits, dim=1)
            kl = (probs * torch.where(msk, log_probs - ref_lp, torch.zeros_like(log_probs))).sum(dim=1).mean()

            chosen_out = out[b_ix, act]
            loss_v = 0.5 * F.smooth_l1_loss(v_pred, ret)
            loss_q = 0.25 * F.smooth_l1_loss(chosen_out[:, 1], r_net)
            loss_rdy = 0.15 * F.binary_cross_entropy_with_logits(chosen_out[:, 2], r_rdy)
            pos_w = torch.where(d_in > 0.5, dealin_pos_weight, 1.0)
            loss_din = 0.20 * F.binary_cross_entropy_with_logits(chosen_out[:, 3], d_in, weight=pos_w)

            loss = loss_pi + loss_v + loss_q + loss_rdy + loss_din + kl_coef * kl - ent_coef * ent
            if logit_l2_coef or relative_scale_coef:
                logit_l2 = out[:, :, 0][msk].square().mean()
                loss = loss + logit_l2_coef * logit_l2
                stats["logit_l2"] += float(logit_l2)
            if relative_scale_coef:
                ref_l2 = ref_out[:, :, 0][msk].square().mean()
                log_rms_ratio = 0.5 * (logit_l2.clamp_min(1e-8).log() - ref_l2.clamp_min(1e-8).log())
                loss = loss + relative_scale_coef * log_rms_ratio.square()
                stats["reference_logit_l2"] += float(ref_l2)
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


def rollout_logits(logits, mask, temperature=1.0):
    centered = logits - logits.max(dim=1, keepdim=True).values
    return (centered / temperature).clamp_min(-40.0).masked_fill(~mask, -1e9)


def write_graduation_summary(grad: dict, out_md: Path) -> None:
    def fmt_arm(title: str, arm: dict, ref_label: str) -> list[str]:
        return [
            f"- **{title}**（{arm['walls']} 副保留牌墙 × 4 座 = {arm['games_per_arm']} 局/方）：",
            f"  - 职业 AI（`pro_best`）：场均净分 `{arm['cand_net'][0]:+.3f}` `[{arm['cand_net'][1]:+.2f}, {arm['cand_net'][2]:+.2f}]` · 叫牌率 `{arm['cand_ready_pct'][0]:.1f}%` · 胡牌率 `{arm['cand_win_pct'][0]:.1f}%` · 放炮率 `{arm['cand_dealin_pct'][0]:.1f}%`",
            f"  - 对照基准（`{ref_label}`）：场均净分 `{arm['ref_net'][0]:+.3f}` `[{arm['ref_net'][1]:+.2f}, {arm['ref_net'][2]:+.2f}]` · 叫牌率 `{arm['ref_ready_pct'][0]:.1f}%` · 胡牌率 `{arm['ref_win_pct'][0]:.1f}%` · 放炮率 `{arm['ref_dealin_pct'][0]:.1f}%`",
            f"  - 同墙配对净胜差（职业 − {ref_label}）：**`{arm['net_diff'][0]:+.3f}` 分/局，95% CI `[{arm['net_diff'][1]:+.2f}, {arm['net_diff'][2]:+.2f}]`**",
        ]

    lines = ["# 职业级自学习 AI（`pro-ai-v2`）毕业评估报告", ""]
    lines.extend(fmt_arm("1. 正面单挑 3× 大师 v1 桌", grad["vs_master_v1"], "大师 v1"))
    lines.extend(fmt_arm("2. 对抗 3× 老牌友桌", grad["vs_medium_table"], "老牌友"))
    lines.extend(fmt_arm("3. 对抗混合风格桌（老牌友+快手+铁壁）", grad["vs_mixed"], "老牌友"))
    out_md.write_text("\n".join(lines) + "\n", encoding="utf-8")


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--godot", required=True, type=Path)
    p.add_argument("--out", required=True, type=Path)
    p.add_argument("--sl-bin", required=True, type=Path)
    p.add_argument("--init-bin", type=Path, default=None)
    p.add_argument("--master-v1", required=True, type=Path)
    p.add_argument("--iters", type=int, default=20)
    p.add_argument("--games-per-iter", type=int, default=1600)
    p.add_argument("--workers", type=int, default=24)
    p.add_argument("--eval-every", type=int, default=5)
    p.add_argument("--eval-walls", type=int, default=100)
    p.add_argument("--grad-walls", type=int, default=250)
    p.add_argument("--init-logit-scale", type=float, default=1.0)
    p.add_argument("--paired-cv", action="store_true")
    p.add_argument("--kl-start", type=float, default=0.018)
    p.add_argument("--kl-end", type=float, default=0.005)
    p.add_argument("--ent-start", type=float, default=0.008)
    p.add_argument("--ent-end", type=float, default=0.0015)
    p.add_argument("--lr-start", type=float, default=2.0e-4)
    p.add_argument("--lr-end", type=float, default=3.0e-5)
    p.add_argument("--temp-start", type=float, default=1.0)
    p.add_argument("--temp-end", type=float, default=1.0)
    p.add_argument("--wall-offset", type=int, default=7100000)
    p.add_argument("--device", choices=["auto", "cpu", "cuda"], default="auto")
    p.add_argument("--gaming-safe", action="store_true")
    args = p.parse_args()
    args.out = args.out.resolve()
    args.sl_bin = args.sl_bin.resolve()
    init_src = args.init_bin.resolve() if args.init_bin else args.sl_bin
    args.master_v1 = args.master_v1.resolve()

    workers = args.workers
    low_priority = False
    if args.gaming_safe:
        device = torch.device("cpu")
        torch.set_num_threads(min(6, os.cpu_count() or 6))
        workers = min(args.workers, 6)
        low_priority = True
        if os.name == "nt":
            ctypes.windll.kernel32.SetPriorityClass(ctypes.windll.kernel32.GetCurrentProcess(), 0x00000040)
    elif args.device == "cpu":
        device = torch.device("cpu")
    elif args.device == "cuda":
        device = torch.device("cuda")
    else:
        device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(
        f"PPOv2 config: device={device} workers={workers} low_priority={low_priority} "
        f"gaming_safe={args.gaming_safe} paired_cv={args.paired_cv} init_logit_scale={args.init_logit_scale}",
        flush=True,
    )

    models_dir = args.out / "models"
    snaps_dir = models_dir / "snapshots"
    snaps_dir.mkdir(parents=True, exist_ok=True)

    current_bin = models_dir / "pro_current.bin"
    best_bin = models_dir / "pro_best.bin"
    anchor_bin = models_dir / "pro_anchor.bin"
    opt_path = models_dir / "pro_opt.pt"
    hist_path = args.out / "ppo_history.json"

    snap_0 = snaps_dir / "snap_00.bin"
    if not snap_0.exists():
        shutil.copy2(init_src, snap_0)
    snap_files = sorted(snaps_dir.glob("snap_*.bin")) or [snap_0]

    best_score = -1e9
    history = []
    start_iter = 1
    need_baseline_eval = False

    if hist_path.exists() and current_bin.exists():
        history = json.loads(hist_path.read_text(encoding="utf-8"))
        if history:
            start_iter = int(history[-1]["iter"]) + 1
            net = load_bin(current_bin, str(device))
            scores = [float(r["composite_score"]) for r in history if "composite_score" in r]
            if scores:
                best_score = max(scores)
            print(f"Resuming Pro v2 PPO from iter {start_iter}/{args.iters} (best_score={best_score:+.2f})", flush=True)
        else:
            need_baseline_eval = True
            net = load_bin(init_src, str(device))
    else:
        need_baseline_eval = True
        net = load_bin(init_src, str(device))

    if need_baseline_eval:
        # Keep unsoftened init weights as best_bin baseline; soften active net + anchor together
        export_bin(net, best_bin)
        torch.save(net.state_dict(), models_dir / "pro_best.pt")
        if abs(args.init_logit_scale - 1.0) > 1e-6:
            with torch.no_grad():
                net.fc_out.weight.data[0].mul_(float(args.init_logit_scale))
                net.fc_out.bias.data[0].mul_(float(args.init_logit_scale))
        export_bin(net, current_bin)
        shutil.copy2(current_bin, anchor_bin)

    anchor_net = load_bin(anchor_bin if anchor_bin.exists() else current_bin, str(device))
    for param in anchor_net.parameters():
        param.requires_grad_(False)

    opt = torch.optim.AdamW(net.parameters(), lr=args.lr_start, weight_decay=1e-4)
    if not need_baseline_eval and opt_path.exists():
        opt_state = torch.load(opt_path, map_location=device, weights_only=True)
        opt.load_state_dict(opt_state)
        print("Loaded optimizer checkpoint pro_opt.pt", flush=True)

    pool = GodotBatchPool(args.godot, args.out / "workers_ppo", workers=workers, low_priority=low_priority)
    try:
        if need_baseline_eval:
            ev_v1_0 = evaluate_vs_opponents(
                pool, best_bin, 9700000, args.eval_walls,
                ["master_v1", "master_v1", "master_v1"], "master_v1",
                extra_models={"master_v1": str(args.master_v1)}, cand_role="pro",
            )
            ev_mix_0 = evaluate_vs_opponents(
                pool, best_bin, 9700000, args.eval_walls,
                ["medium", "speed", "defense"], "medium", cand_role="pro",
            )
            comp_0 = 0.70 * float(ev_v1_0["net_diff"][0]) + 0.30 * float(ev_mix_0["net_diff"][0])
            best_score = comp_0
            history.append({
                "iter": 0,
                "eval_vs_master_v1": ev_v1_0,
                "eval_vs_mixed": ev_mix_0,
                "composite_score": comp_0,
                "note": "baseline_unsoftened",
            })
            hist_path.write_text(json.dumps(history, ensure_ascii=False, indent=2), encoding="utf-8")
            print(
                f"[PPOv2 00/{args.iters}] baseline vs_v1={ev_v1_0['net_diff'][0]:+.2f} "
                f"[{ev_v1_0['net_diff'][1]:+.2f}, {ev_v1_0['net_diff'][2]:+.2f}] "
                f"| vs_mix={ev_mix_0['cand_net'][0]:+.2f} diff={ev_mix_0['net_diff'][0]:+.2f} "
                f"| comp={comp_0:+.2f}",
                flush=True,
            )

        for it in range(start_iter, args.iters + 1):
            t0 = time.time()
            frac = 1.0 - (it - 1) / max(1, args.iters - 1)
            lr_now = args.lr_end + (args.lr_start - args.lr_end) * frac
            for pg in opt.param_groups:
                pg["lr"] = lr_now
            ent_coef = args.ent_end + (args.ent_start - args.ent_end) * frac
            kl_coef = args.kl_end + (args.kl_start - args.kl_end) * frac
            temp_now = args.temp_end + (args.temp_start - args.temp_end) * frac

            models_map = {"pro": str(current_bin), "master_v1": str(args.master_v1)}
            for si, sp in enumerate(snap_files[-4:]):
                models_map[f"snap_{si}"] = str(sp)
            snap_keys = [k for k in models_map if k.startswith("snap_")]

            wall_start = args.wall_offset + it * (args.games_per_iter // 2 + 50)
            if args.paired_cv:
                deals = build_paired_league_deals(args.games_per_iter, wall_start, snap_keys, seed=9000 + it)
            else:
                deals = build_league_deals(args.games_per_iter, wall_start, snap_keys, seed=9000 + it)

            games = pool.run_deals(
                deals,
                models=models_map,
                collect_samples=True,
                record_roles=["pro"],
                explore=True,
                explore_roles=["pro"],
                temperature=temp_now,
                chunk_size=12,
                feature_version=2,
            )
            batch, m_stats = pack_ppo_v2_batch(games, use_paired_cv=args.paired_cv)
            upd = ppo_update_v2(net, anchor_net, opt, batch, device, ent_coef=ent_coef, kl_coef=kl_coef)
            export_bin(net, current_bin)
            torch.save(opt.state_dict(), opt_path)

            row = {
                "iter": it,
                "rollout_sec": round(time.time() - t0, 1),
                "decisions": int(len(batch["actions"])),
                "temp": round(temp_now, 4),
                **m_stats,
                **upd,
            }

            if it % max(1, args.eval_every) == 0 or it == args.iters:
                ev_v1 = evaluate_vs_opponents(
                    pool, current_bin, 9700000, args.eval_walls,
                    ["master_v1", "master_v1", "master_v1"], "master_v1",
                    extra_models={"master_v1": str(args.master_v1)}, cand_role="pro",
                )
                ev_mixed = evaluate_vs_opponents(
                    pool, current_bin, 9700000, args.eval_walls,
                    ["medium", "speed", "defense"], "medium", cand_role="pro",
                )
                comp = 0.70 * float(ev_v1["net_diff"][0]) + 0.30 * float(ev_mixed["net_diff"][0])
                row["eval_vs_master_v1"] = ev_v1
                row["eval_vs_mixed"] = ev_mixed
                row["composite_score"] = comp
                print(
                    f"[PPOv2 {it:02d}/{args.iters}] sec={row['rollout_sec']} dec={row['decisions']} "
                    f"| vs_v1={ev_v1['net_diff'][0]:+.2f} [{ev_v1['net_diff'][1]:+.2f}, {ev_v1['net_diff'][2]:+.2f}] "
                    f"| vs_mix={ev_mixed['cand_net'][0]:+.2f} dealin={ev_mixed['cand_dealin_pct'][0]:.2f}% "
                    f"ready={ev_v1['cand_ready_pct'][0]:.1f}% kl={upd['kl']:.4f} ent={upd['ent']:.4f} "
                    f"cv={m_stats['cv_coef']:.2f}({m_stats['cv_var_red_pct']:.1f}%)",
                    flush=True,
                )
                if comp > best_score and float(ev_v1["net_diff"][0]) > -0.25 and float(ev_mixed["cand_net"][0]) > 1.5:
                    best_score = comp
                    shutil.copy2(current_bin, best_bin)
                    shutil.copy2(current_bin, anchor_bin)
                    torch.save(net.state_dict(), models_dir / "pro_best.pt")
                    anchor_net = load_bin(anchor_bin, str(device))
                    for param in anchor_net.parameters():
                        param.requires_grad_(False)
                    print(f"  -> New best Pro v2 checkpoint! comp={best_score:+.2f}", flush=True)
                sp_next = snaps_dir / f"snap_{it:02d}.bin"
                shutil.copy2(current_bin, sp_next)
                snap_files.append(sp_next)
            else:
                print(
                    f"[PPOv2 {it:02d}/{args.iters}] sec={row['rollout_sec']} dec={row['decisions']} "
                    f"train_net={m_stats['train_net']:+.2f} pair_diff={m_stats['paired_net_diff']:+.2f} "
                    f"cv={m_stats['cv_coef']:.2f}({m_stats['cv_var_red_pct']:.1f}%) "
                    f"ready={m_stats['train_ready_pct']:.1f}% kl={upd['kl']:.4f} ent={upd['ent']:.4f}",
                    flush=True,
                )
            history.append(row)
            hist_path.write_text(json.dumps(history, ensure_ascii=False, indent=2), encoding="utf-8")

        grad_dir = args.out / "graduation"
        grad_dir.mkdir(parents=True, exist_ok=True)
        grad_v1 = evaluate_vs_opponents(
            pool, best_bin, 4291000, args.grad_walls,
            ["master_v1", "master_v1", "master_v1"], "master_v1",
            extra_models={"master_v1": str(args.master_v1)}, cand_role="pro",
        )
        grad_med = evaluate_vs_opponents(
            pool, best_bin, 4291000, args.grad_walls,
            ["medium", "medium", "medium"], "medium", cand_role="pro",
        )
        grad_mixed = evaluate_vs_opponents(
            pool, best_bin, 4291000, args.grad_walls,
            ["medium", "speed", "defense"], "medium", cand_role="pro",
        )
        grad = {
            "best_bin": str(best_bin),
            "vs_master_v1": grad_v1,
            "vs_medium_table": grad_med,
            "vs_mixed": grad_mixed,
        }
        (grad_dir / "results.json").write_text(json.dumps(grad, ensure_ascii=False, indent=2), encoding="utf-8")
        write_graduation_summary(grad, grad_dir / "summary.md")
        print("PRO_V2_GRADUATION:", json.dumps(grad, ensure_ascii=False, indent=2), flush=True)
    finally:
        pool.close()


if __name__ == "__main__":
    main()
