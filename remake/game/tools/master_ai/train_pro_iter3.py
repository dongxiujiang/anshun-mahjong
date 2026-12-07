"""Iteration 3 training. This module only schedules SL, PPO and dev walls."""
import argparse
import ctypes
import hashlib
import json
import os
import shutil
import tempfile
import time
from pathlib import Path

import numpy as np
import torch
import torch.nn.functional as F

from master_net import export_bin, load_bin
from master_rollout import GAME_DIR, GodotBatchPool
from eval_paired import bootstrap_ci
from train_ppo_v2 import FIXED_OPPONENTS, pack_ppo_v2_batch, ppo_update_v2
from verify_equiv import verify_model


ROOT = GAME_DIR.parents[1] / "build" / "pro-iter"
BASE = ROOT / "baseline" / "pro_policy_v2.bin"
MASTER = ROOT / "baseline" / "master_policy_v1.bin"
SEARCH = GAME_DIR / "src" / "ai" / "ProSearch.gd"
SL_START, PPO_START = 9100000, 9300000
DEV_STARTS = (7500000, 7600000)
STYLES = FIXED_OPPONENTS
MEMORY_CEILING = 16 * 1024**3
EVAL_WEIGHTS = (0.25, 0.40, 0.60, 0.80)


def save_json(path, value):
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(value, indent=2, allow_nan=False), encoding="utf-8")
    tmp.replace(path)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def memory_status():
    # MEMORYSTATUSEX, including system-wide resident RAM and available RAM.
    buf = (ctypes.c_uint64 * 8)()
    ctypes.cast(buf, ctypes.POINTER(ctypes.c_uint32))[0] = ctypes.sizeof(buf)
    if not ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(buf)):
        raise OSError("GlobalMemoryStatusEx failed")
    total, available = int(buf[1]), int(buf[2])
    return total - available, available


def memory_guard(extra=0):
    used, available = memory_status()
    if used + extra >= MEMORY_CEILING or available - extra < 1024**3:
        raise MemoryError(f"RAM guard: used={used / 1024**3:.2f} GiB, available={available / 1024**3:.2f} GiB")
    return round(used / 1024**3, 3)


class GuardedPool(GodotBatchPool):
    def _run_chunk(self, job):
        memory_guard()
        return super()._run_chunk(job)


def teacher_deals(start, count):
    deals = []
    for i in range(start, start + count):
        seat = i // 10 % 4
        if i % 10 < 4:
            roles = ["master_v1"] * 4
            roles[seat] = "pro"
        elif i % 10 < 8:
            style = (i // 10 + i % 10) % 4
            roles = ["pro"] * 4
            roles[(seat + 1) % 4] = STYLES[style]
            roles[(seat + 3) % 4] = STYLES[(style + 1) % 4]
        else:
            roles = ["pro"] * 4
        deals.append(dict(wall_seed=SL_START + i, dealer=i % 4, roles=roles))
    assert SL_START <= deals[0]["wall_seed"] <= deals[-1]["wall_seed"] < PPO_START
    return deals


def check_games(deals, games, *, samples=True):
    assert len(deals) == len(games)
    for d, g in zip(deals, games):
        assert all(g[key] == d[key] for key in d), (d, g.keys())
        if samples:
            for seat, role in enumerate(d["roles"]):
                rows = g["samples"][seat]
                assert role == "pro" or not rows
                assert all(0 <= row["a"] < row["k"] for row in rows)
                assert sum(row["direct_dealin"] for row in rows) == int(g["dealt_in"][seat] and role == "pro"), d


def collect_teacher(pool, out, count):
    folder = out / "teacher"
    folder.mkdir(exist_ok=True)
    files, stats = [], []
    for start in range(0, count, 240):
        path = folder / f"{start:05d}.npz"
        info = path.with_suffix(".json")
        deals = teacher_deals(start, min(count - start, 240))
        if not (path.exists() and info.exists()):
            used = memory_guard(extra=1024**3)
            t0 = time.monotonic()
            games = pool.run_deals(deals, {"pro": BASE, "master_v1": MASTER}, collect_samples=True,
                                   record_roles=["pro"], feature_version=2, pro_search_roles=["pro"], chunk_size=4)
            check_games(deals, games)
            batch, _ = pack_ppo_v2_batch(games, compact=True)
            shard = {k: batch[k] for k in ("states", "cands", "masks", "actions", "r_nets", "r_readys", "d_ins")}
            tmp = path.with_suffix(".tmp.npz")
            np.savez(tmp, **shard)
            tmp.replace(path)
            row = dict(games=len(games), samples=len(shard["actions"]), direct_dealin=int(shard["d_ins"].sum()),
                       first_wall=deals[0]["wall_seed"], last_wall=deals[-1]["wall_seed"],
                       sec=round(time.monotonic() - t0, 2), used_gib_at_start=used)
            save_json(info, row)
            del games, batch, shard
        row = json.loads(info.read_text(encoding="utf-8"))
        assert row["first_wall"] == deals[0]["wall_seed"] and row["last_wall"] == deals[-1]["wall_seed"]
        print("SL shard", row, flush=True)
        files.append(path)
        stats.append(row)
    save_json(out / "sl_collection.json", stats)
    return files


def sl_pass(net, files, rng, opt=None):
    totals = np.zeros(5)
    with torch.set_grad_enabled(opt is not None):
        for path in files:
            with np.load(path) as data:
                tensors = [torch.from_numpy(data[k]) for k in ("states", "cands", "masks", "actions", "r_nets", "r_readys", "d_ins")]
            order = rng.permutation(len(tensors[3])) if opt else np.arange(len(tensors[3]))
            for ix in np.array_split(order, (len(order) + 2047) // 2048):
                st, cf, mask, actions, net_target, ready, dealin = (x[ix] for x in tensors)
                out, value = net(st, cf)
                logits = out[:, :, 0].masked_fill(~mask, -1e9)
                ce = F.cross_entropy(logits, actions)
                logit_l2 = out[:, :, 0][mask].square().mean()
                if opt is not None:
                    chosen = out[torch.arange(len(ix)), actions]
                    loss = (ce + 0.30 * F.smooth_l1_loss(value, net_target)
                            + 0.25 * F.smooth_l1_loss(chosen[:, 1], net_target)
                            + 0.20 * F.binary_cross_entropy_with_logits(chosen[:, 2], ready)
                            + 0.25 * F.binary_cross_entropy_with_logits(chosen[:, 3], dealin, pos_weight=dealin.new_tensor(5.0))
                            + 3e-4 * logit_l2)
                    opt.zero_grad()
                    loss.backward()
                    torch.nn.utils.clip_grad_norm_(net.parameters(), 2.0)
                    opt.step()
                totals += [len(ix), float(ce) * len(ix), int((logits.argmax(1) == actions).sum()),
                           float(logit_l2) * int(mask.sum()), int(mask.sum())]
    n, ce_sum, hits, sq_sum, candidates = totals.tolist()
    return dict(ce=ce_sum / n, accuracy=hits / n, logit_rms=float(np.sqrt(sq_sum / candidates)), samples=int(n))


def train_sl(files, out, godot):
    rng = np.random.default_rng(20261207)
    assert len(files) >= 2
    validation = files[-max(1, len(files) // 15):]
    training = files[:-len(validation)]
    net = load_bin(BASE)
    baseline = sl_pass(net, validation, rng)
    with torch.no_grad():
        net.fc_out.weight[0].mul_(0.12)
        net.fc_out.bias[0].mul_(0.12)
    opt = torch.optim.AdamW(net.parameters(), lr=3e-5, weight_decay=1e-4)
    models = out / "models"
    best = models / "pro_sl_iter3.bin"
    rows = []
    best_loss = float("inf")
    for epoch in range(1, 9):
        memory_guard()
        t0 = time.monotonic()
        tr = sl_pass(net, rng.permutation(training), rng, opt)
        val = sl_pass(net, validation, rng)
        loss = val["ce"] + 3e-4 * val["logit_rms"] ** 2
        if loss < best_loss:
            best_loss = loss
            export_bin(net, best)
        row = dict(epoch=epoch, train=tr, validation=val, selection_loss=loss,
                   selected=loss == best_loss, sec=round(time.monotonic() - t0, 2))
        rows.append(row)
        save_json(out / "sl_history.json", dict(baseline=baseline, epochs=rows))
        print("SL epoch", row, flush=True)
    err = verify_model(best, 2, str(godot))
    save_json(out / "sl_equivalence.json", dict(max_abs_error=err, sha256=sha(best)))
    return best


def league_deals(iteration, count, snapshot_count):
    assert count > 0 and count % 40 == 0
    rng = np.random.default_rng(9300000 + iteration)
    start = PPO_START + (iteration - 1) * (count // 2)
    deals = []
    for i in range(count // 2):
        wall = start + i
        bucket = i % 20
        block = i // 20
        dealer = (block + bucket + iteration) % 4
        if bucket < 8:
            a = ["master_v1"] * 4
            b = a.copy()
            b[(block + bucket // 2) % 4] = "pro"
            arms = ("ref", "cand")
        else:
            if bucket < 15:
                opponents = ["baseline", f"snapshot_{rng.integers(snapshot_count)}"]
            else:
                opponents = [STYLES[k] for k in rng.choice(len(STYLES), size=2, replace=False)]
            a = ["pro", opponents[0], "pro", opponents[1]]
            b = [opponents[0], "pro", opponents[1], "pro"]
            arms = ("dup_a", "dup_b")
        for leg, (arm, roles) in enumerate(zip(arms, (a, b))):
            deals.append(dict(wall_seed=wall, dealer=dealer, roles=roles, pair_id=wall,
                              pair_arm=arm, rng_seed=wall * 41 + leg))
    assert len(deals) == count and all(PPO_START <= d["wall_seed"] for d in deals)
    return deals


def dev_eval(pool, model, walls, weight=0.25):
    assert 1 <= walls <= 150
    t0 = time.monotonic()
    result = dict(model=str(model), sha256=sha(model), w_logit=weight)
    for key, start, opponents in zip(("vs_master", "vs_mixed"), DEV_STARTS,
                                     (["high"] * 3, ["medium", "speed", "defense"])):
        deals = []
        for w in range(walls):
            for seat in range(4):
                roles = ["pro"] * 4
                for j in range(3):
                    roles[(seat + j + 1) % 4] = opponents[(w + j) % 3]
                deals.append(dict(wall_seed=start + w, dealer=seat, roles=roles))
        games = pool.run_deals(deals, {"pro": model}, pro_search_roles=["pro"],
                               pro_search_cfg={"w_logit": weight}, chunk_size=8)
        check_games(deals, games, samples=False)
        fields = ("net", "win_pct", "ready_pct", "dealin_pct")
        seat_stats = []
        for g in games:
            s = g["dealer"]
            seat_stats.append([g["deltas"][s], 100 * g["wins"][s],
                               100 * int(g["ready_turns"][s] >= 0), 100 * g["dealt_in"][s]])
        per_wall = np.asarray(seat_stats).reshape(walls, 4, len(fields)).mean(axis=1)
        result[key] = {k: bootstrap_ci(col) for k, col in zip(fields, per_wall.T)}
        result[key]["per_wall"] = per_wall.tolist()
        result[key]["wall_range"] = [start, start + walls - 1]
    result["composite"] = float(composite_walls(result).mean())
    result["seconds"] = round(time.monotonic() - t0, 2)
    print("Dev", model.name, weight, f"score={result['composite']:.4f}",
          {arm: {k: round(result[arm][k][0], 3) for k in ("net", "win_pct", "ready_pct", "dealin_pct")}
           for arm in ("vs_master", "vs_mixed")}, flush=True)
    return result


def composite_walls(result):
    # 5 pp more wins or 2.5 pp fewer deal-ins count as +0.25 net/round.
    weights = np.array([1.0, 0.05, 0.0, -0.10])
    return (0.55 * np.asarray(result["vs_master"]["per_wall"]) @ weights
            + 0.45 * np.asarray(result["vs_mixed"]["per_wall"]) @ weights)


def contextual_dev(result, baseline):
    result["paired_composite_diff"] = bootstrap_ci(composite_walls(result) - composite_walls(baseline))
    for key in ("vs_master", "vs_mixed"):
        result[key]["paired_net_diff"] = bootstrap_ci(np.asarray(result[key]["per_wall"])[:, 0]
                                                     - np.asarray(baseline[key]["per_wall"])[:, 0])
    return result


def dev_pass(candidate):
    return (candidate["paired_composite_diff"][1] > 0.0
            and all(candidate[key]["paired_net_diff"][0] > 0.0 for key in ("vs_master", "vs_mixed")))


def ppo_rollout(pool, iteration, count, active, snapshots):
    deals = league_deals(iteration, count, len(snapshots))
    models = {"pro": active, "master_v1": MASTER, "baseline": BASE}
    models.update({f"snapshot_{i}": p for i, p in enumerate(snapshots)})
    opponents = [k for k in models if k == "baseline" or k.startswith("snapshot_")]
    games = pool.run_deals(deals, models, collect_samples=True, record_roles=["pro"], explore=True,
                           explore_roles=["pro"], feature_version=2, pro_search_roles=opponents, chunk_size=8)
    check_games(deals, games)
    batch, stats = pack_ppo_v2_batch(games, use_paired_cv=True, direct_dealin_penalty=0.22,
                                     win_bonus=0.05, compact=True)
    stats.update(games=len(games), learner_games=sum("pro" in d["roles"] for d in deals),
                 first_wall=deals[0]["wall_seed"], last_wall=deals[-1]["wall_seed"],
                 decisions=len(batch["actions"]), direct_dealin=int(batch["d_ins"].sum()))
    return batch, stats


def train_ppo(pool, out, sl, args):
    models = out / "models"
    hist_path = out / "ppo_history.json"
    best_bin = models / "pro_best.bin"
    if hist_path.exists():
        history = json.loads(hist_path.read_text(encoding="utf-8"))
    else:
        baseline = dev_eval(pool, BASE, args.eval_walls)
        sl_eval = contextual_dev(dev_eval(pool, sl, args.eval_walls), baseline)
        history = [dict(iter=0, model=str(sl), baseline=baseline, dev=sl_eval, selected=True)]
        save_json(hist_path, history)
    baseline = history[0]["baseline"]
    best = next(row for row in reversed(history) if row.get("selected"))
    best_path = Path(best["model"])
    shutil.copyfile(best_path, best_bin)
    evaluated = [row for row in history if "dev" in row]
    misses = len(evaluated) - 1 - evaluated.index(best)
    start = history[-1]["iter"] + 1
    net = load_bin(Path(history[-1]["model"]))
    anchor = load_bin(best_path)
    anchor.requires_grad_(False)
    opt = torch.optim.AdamW(net.parameters(), lr=2e-5, weight_decay=1e-4)
    if start > 1:
        opt.load_state_dict(torch.load(models / f"ppo_{start - 1:02d}.pt", map_location="cpu", weights_only=True))
    for it in range(start, args.iters + 1):
        if misses >= 2:
            break
        used = memory_guard(extra=512 * 1024**2)
        t0 = time.monotonic()
        torch.manual_seed(20261207 + it)
        selected = [Path(row["model"]) for row in history if row.get("selected")]
        batch, stats = ppo_rollout(pool, it, args.games_per_iter, Path(history[-1]["model"]), selected[-4:])
        rollout_sec = time.monotonic() - t0
        opt.param_groups[0]["lr"] = 2e-5 - 1.2e-5 * (it - 1) / max(1, args.iters - 1)
        upd = ppo_update_v2(net, anchor, opt, batch, torch.device("cpu"), epochs=3, mb_size=2048,
                            kl_coef=0.06, ent_coef=0.003, logit_l2_coef=3e-4, match_rollout=True)
        del batch
        current = models / f"ppo_{it:02d}.bin"
        export_bin(net, current)
        torch.save(opt.state_dict(), current.with_suffix(".pt"))
        row = dict(iter=it, model=str(current), sha256=sha(current), lr=opt.param_groups[0]["lr"],
                   rollout_sec=round(rollout_sec, 2), update_sec=round(time.monotonic() - t0 - rollout_sec, 2),
                   used_gib_at_start=used, **stats, **upd)
        row["logit_rms"] = float(np.sqrt(upd["logit_l2"]))
        if it % args.eval_every == 0 or it == args.iters:
            row["dev"] = contextual_dev(dev_eval(pool, current, args.eval_walls), baseline)
            old_dev, new_dev = best["dev"], row["dev"]
            clears_gate = dev_pass(new_dev)
            if clears_gate > dev_pass(old_dev) or (clears_gate == dev_pass(old_dev)
                                                   and new_dev["composite"] > old_dev["composite"] + 0.02):
                row["selected"] = True
                best = row
                misses = 0
                anchor = load_bin(current)
                anchor.requires_grad_(False)
            else:
                misses += 1
            row["consecutive_dev_misses"] = misses
        history.append(row)
        save_json(hist_path, history)
        if row.get("selected"):
            shutil.copyfile(current, best_bin)
        print("PPO", {k: v for k, v in row.items() if k != "dev"}, flush=True)

    sweep_path = out / "rerank_sweep.json"
    sweep = json.loads(sweep_path.read_text(encoding="utf-8")) if sweep_path.exists() else [best["dev"]]
    for weight in EVAL_WEIGHTS[len(sweep):]:
        sweep.append(contextual_dev(dev_eval(pool, best_bin, args.eval_walls, weight), baseline))
        save_json(sweep_path, sweep)
    winner = max(sweep, key=lambda result: (dev_pass(result), result["composite"]))
    save_json(out / "selection.json", dict(model=str(best_bin), sha256=sha(best_bin), iter=best["iter"],
                                           last_iter=history[-1]["iter"], early_stop=misses >= 2,
                                           dev_gate_passed=dev_pass(winner), winner=winner))
    print("Selection", best["iter"], winner["w_logit"], "dev_gate_passed=", dev_pass(winner), flush=True)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--godot", required=True, type=Path)
    p.add_argument("--out", required=True, type=Path)
    p.add_argument("--device", required=True, choices=["cpu"])
    p.add_argument("--workers", default=24, type=int, choices=range(1, 25))
    p.add_argument("--sl-games", default=7200, type=int)
    p.add_argument("--collect-only", action="store_true")
    p.add_argument("--iters", default=25, type=int)
    p.add_argument("--games-per-iter", default=2400, type=int)
    p.add_argument("--eval-every", default=5, type=int)
    p.add_argument("--eval-walls", default=150, type=int)
    args = p.parse_args()
    if not (1 <= args.sl_games <= 8000 and 1 <= args.iters <= 30 and 1 <= args.eval_walls <= 150
            and 1 <= args.eval_every <= 5 and args.games_per_iter > 0 and args.games_per_iter % 40 == 0):
        p.error("require 1–8000 SL games, 1–30 iterations, 1–150 dev walls, eval every 1–5 iterations, and PPO games in multiples of 40")
    torch.set_num_threads(16)
    torch.manual_seed(20261207)
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    inputs = dict(search=sha(SEARCH), pro=sha(BASE), master=sha(MASTER), sl_games=args.sl_games)
    manifest = out / "inputs.json"
    if manifest.exists():
        assert json.loads(manifest.read_text(encoding="utf-8")) == inputs
    else:
        save_json(manifest, inputs)
    os.environ["APPDATA"] = str(out / "userdata")
    os.environ["HF_HOME"] = str(out / "hf_cache")
    tempfile.tempdir = str(out)
    pool = GuardedPool(args.godot, out, workers=args.workers)
    try:
        files = collect_teacher(pool, out, args.sl_games)
        if not args.collect_only:
            sl = out / "models" / "pro_sl_iter3.bin"
            sl_equiv = out / "sl_equivalence.json"
            if sl_equiv.exists():
                assert json.loads(sl_equiv.read_text(encoding="utf-8"))["sha256"] == sha(sl)
            else:
                # Release idle rollout RAM during CPU optimization.
                pool.close()
                sl = train_sl(files, out, args.godot)
                pool = GuardedPool(args.godot, out, workers=args.workers)
            config = dict(iters=args.iters, games_per_iter=args.games_per_iter, eval_every=args.eval_every,
                          eval_walls=args.eval_walls)
            config_path = out / "ppo_config.json"
            if config_path.exists():
                assert json.loads(config_path.read_text(encoding="utf-8")) == config
            else:
                save_json(config_path, config)
            train_ppo(pool, out, sl, args)
    finally:
        pool.close()


if __name__ == "__main__":
    main()
