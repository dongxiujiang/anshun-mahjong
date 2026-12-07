"""Iteration 4 CPU PPO and matched-wall ProSearch validation."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading
import time

import numpy as np
import torch
import torch.nn.functional as F

import train_pro_iter3 as previous
from master_net import export_bin, load_bin
from train_pro_iter3 import BASE, DEV_STARTS, GAME_DIR, MASTER, ROOT, SEARCH, GuardedPool, check_games, save_json, sha
from train_ppo_v2 import FIXED_OPPONENTS, pack_ppo_v2_batch, ppo_update_v2, rollout_logits
from verify_equiv import verify_model

sys.path.insert(0, str(ROOT))
from eval_pro_suite import bootstrap_ci, build_arm_deals, compare_against, run_deals


ARMS = {"vs_master": ["high"] * 3, "vs_mixed": ["medium", "speed", "defense"]}
AUDIT = ("anti_intuitive_isolated_breaks", "reckless_charge_breaks", "worse_shanten_breaks")
TAG = "iter4_codex_final"
LIVE = GAME_DIR / "assets/ai/pro_policy_v2.bin"
TRAIN_START = 9_500_000
WALLS = 150
LEARNER_GAMES = 2080
PILOT_GAMES = 80
MAX_ITERS = 24
GIB = 1024**3
previous.MEMORY_CEILING = int(14.5 * GIB)


def read(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def stage_project(out, model):
    stage = out / "project"
    project = stage / "remake/game"
    if not project.exists():
        shutil.copytree(GAME_DIR, project)
        shutil.copytree(ROOT.parents[1] / "docs", stage / "docs")
        shutil.copyfile(GAME_DIR.parent / "version.json", project.parent / "version.json")
        shutil.copyfile(ROOT / "iter2_safe_sandbox/remake/game/acceptance-ca.crt", project / "acceptance-ca.crt")
        (project / "override.cfg").write_text('[network]\ntls/certificate_bundle_override="res://acceptance-ca.crt"\n', encoding="utf-8")
    assert sha(project / SEARCH.relative_to(GAME_DIR)) == sha(SEARCH)
    shutil.copyfile(model, project / LIVE.relative_to(GAME_DIR))
    return project


def dev_eval(out, model, args):
    project = stage_project(out, model)
    result = dict(model=str(model), sha256=sha(model), w_logit=0.25)
    t0 = time.monotonic()
    step_us = steps = 0
    for (arm, opponents), start in zip(ARMS.items(), DEV_STARTS):
        deals = [d for d in build_arm_deals(start, WALLS, opponents, "pro")
                 if d["dealer"] % 2 == (d["wall_seed"] - start) % 2]
        previous.memory_guard(extra=512 * 1024**2)
        games, audit = run_deals(deals, out / "dev_workers" / arm, args.workers,
                                 project=str(project), godot=str(args.godot))
        result[arm] = summarize_dev(games)
        result[arm]["wall_range"] = [start, start + WALLS - 1]
        step_us += audit["pro_step_usec_sum"]
        steps += audit["pro_step_count"]
    result["avg_step_ms"] = step_us / steps / 1000
    result["seconds"] = round(time.monotonic() - t0, 2)
    result["composite"] = float(sum((w * values).mean() for w, values in zip((0.55, 0.45), composite(result))))
    print("Dev", model.name, f"score={result['composite']:+.3f} step={result['avg_step_ms']:.2f}ms", flush=True)
    return result


def summarize_dev(games):
    seat_stats = []
    for g in games:
        s = g["dealer"]
        seat_stats.append([g["deltas"][s], 100 * g["wins"][s],
                           100 * (g["ready_turns"][s] >= 0), 100 * g["dealt_in"][s]])
    data = np.asarray(seat_stats).reshape(WALLS, 2, 4).mean(axis=1)
    stats = {k: bootstrap_ci(v.tolist()) for k, v in zip(("net", "win_pct", "ready_pct", "dealin_pct"), data.T)}
    return dict(stats, walls=WALLS, games=len(games), per_wall=data.tolist())


def composite(result):
    return [np.asarray(result[arm]["per_wall"]) @ [1, 0.05, 0, -0.10] for arm in ARMS]


def probe(out, args):
    folder = out / "probe_models"
    record = out / "probe.json"
    rows = read(record) if record.exists() else []
    if not rows:
        rows.append(dict(source="Iteration 2", scale=1, **dev_eval(out, BASE, args)))
        save_json(record, rows)
    for source in ("pro_sl_iter3", "ppo_10"):
        original = ROOT / "iter3_train/models" / f"{source}.bin"
        for scale in (1, 3, 5, 8):
            if any(row["source"] == source and row["scale"] == scale for row in rows):
                continue
            model = folder / f"{source}_x{scale}.bin"
            if scale == 1:
                model = original
            else:
                net = load_bin(original)
                with torch.no_grad():
                    net.fc_out.weight[0].mul_(scale)
                    net.fc_out.bias[0].mul_(scale)
                export_bin(net, model)
            rows.append(dict(source=source, source_sha256=sha(original), scale=scale, **dev_eval(out, model, args)))
            save_json(record, rows)
    return rows[0]


def league_deals(iteration, learner_games, snapshots, *, pilot=False):
    assert learner_games % 80 == 0 and snapshots
    start = TRAIN_START + (iteration - 1) * 2048 + (0 if pilot else 100)
    rng = np.random.default_rng(start)
    deals = []
    groups = {"master": 7 * learner_games // 80, "league": 7 * learner_games // 40,
              "styles": 3 * learner_games // 20}
    for kind, count in groups.items():
        for _ in range(count):
            wall = start
            start += 1
            dealer = wall % 4
            if kind == "master":
                ref = ["master_v1"] * 4
                tables = [("ref", ref)] + [("cand", ref[:s] + ["pro"] + ref[s + 1:]) for s in range(4)]
            else:
                if kind == "league":
                    opponents = ["baseline", str(rng.choice(snapshots))]
                    if rng.random() < 0.25:
                        opponents = [role + "_search" for role in opponents]
                else:
                    opponents = list(rng.choice(FIXED_OPPONENTS, size=2, replace=False))
                one, two = opponents
                tables = [("dup_a", ["pro", one, "pro", two]), ("dup_b", [one, "pro", two, "pro"])]
            for leg, (arm, roles) in enumerate(tables):
                deals.append(dict(wall_seed=wall, dealer=dealer, roles=roles, pair_id=wall,
                                  pair_arm=arm, rng_seed=wall * 41 + leg))
    n_ref = groups["master"]
    assert len(deals) == learner_games + n_ref
    assert TRAIN_START + (iteration - 1) * 2048 <= deals[0]["wall_seed"] <= deals[-1]["wall_seed"]
    assert deals[-1]["wall_seed"] < TRAIN_START + (iteration - 1) * 2048 + (100 if pilot else 2048)
    return deals


class RolloutPool(GuardedPool):
    def __init__(self, godot, out, workers):
        super().__init__(godot, out, workers=workers)
        self.stop_sampler = threading.Event()
        self.memory_exceeded = False
        self.peak = 0
        self.sampler = threading.Thread(target=self._sample_memory, daemon=True)
        self.sampler.start()

    def _sample_memory(self):
        while not self.stop_sampler.is_set():
            used, available = previous.memory_status()
            self.peak = max(used, self.peak)
            if used >= previous.MEMORY_CEILING or available < GIB:
                self.memory_exceeded = True
                with self.lock:
                    for proc in self.procs:
                        if proc.poll() is None:
                            proc.terminate()
            if self.stop_sampler.wait(0.25):
                return

    def _run_chunk(self, job):
        if self.memory_exceeded:
            raise MemoryError(f"Rollout RAM guard tripped at {self.peak / GIB:.3f} GiB")
        return super()._run_chunk(job)

    def close(self):
        self.stop_sampler.set()
        self.sampler.join()
        super().close()


def collect(pool, iteration, count, active, snapshots, temperature, *, pilot=False):
    deals = league_deals(iteration, count, tuple(snapshots), pilot=pilot)
    models = {"master_v1": MASTER, "pro": active, "baseline": BASE, **snapshots}
    search_roles = sorted({r for d in deals for r in d["roles"] if r.endswith("_search")})
    models.update({r: models[r.removesuffix("_search")] for r in search_roles})
    games = pool.run_deals(deals, models, collect_samples=True, record_roles=["pro"], explore=True,
                           explore_roles=["pro"], temperature=temperature, feature_version=2,
                           pro_search_roles=search_roles, pro_search_cfg={"w_logit": 0.25}, chunk_size=6)
    check_games(deals, games)
    seats = [(g, s) for g in games for s, role in enumerate(g["roles"]) if role == "pro"]
    batch, metrics = pack_ppo_v2_batch(games, use_paired_cv=True, direct_dealin_penalty=0.14,
                                       win_bonus=0.04, compact=True)
    assert len(batch["actions"]) == sum(len(g["samples"][s]) for g, s in seats)
    stats = dict(metrics, games=len(games), learner_games=count, learner_seats=len(seats),
                 search_games=sum(any(r.endswith("_search") for r in d["roles"]) for d in deals),
                 first_wall=deals[0]["wall_seed"], last_wall=deals[-1]["wall_seed"],
                 sampled_wins_pct=100 * sum(g["wins"][s] for g, s in seats) / len(seats),
                 sampled_dealin_pct=100 * sum(g["dealt_in"][s] for g, s in seats) / len(seats),
                 decisions=len(batch["actions"]), direct_dealins=int(batch["d_ins"].sum()))
    return batch, stats


@torch.no_grad()
def policy_logits(net, batch):
    states, cands = (torch.from_numpy(batch[k]) for k in ("states", "cands"))
    mask = torch.from_numpy(batch["masks"])
    logits = torch.cat([net(states[i:i + 2048], cands[i:i + 2048])[0][:, :, 0]
                        for i in range(0, len(states), 2048)]).masked_fill(~mask, -1e9)
    return logits, mask


def entropy(logp, mask):
    return -(logp.exp() * logp.masked_fill(~mask, 0)).sum(1)


def calibrate_temperature(net, batch):
    logits, mask = policy_logits(net, batch)
    choices = mask.sum(1) > 1
    logits, mask = logits[choices], mask[choices]
    top = logits.topk(2, dim=1).values
    gap = float((top[:, 0] - top[:, 1]).median())
    lo, hi = 0.05, max(4.0, 4 * gap)
    for _ in range(18):
        temp = (lo + hi) / 2
        ent = float(entropy(F.log_softmax(rollout_logits(logits, mask, temp), dim=1), mask).mean())
        if ent < 0.25:
            lo = temp
        else:
            hi = temp
    if abs(temp - 1.0) < 1e-4:
        temp = 1.0
    return temp, dict(pilot_ent=ent, pilot_median_top_gap=gap)


def verify_rollout(net, batch, temp):
    logits, mask = policy_logits(net, batch)
    logp = F.log_softmax(rollout_logits(logits, mask, temp), dim=1)
    actions = torch.from_numpy(batch["actions"]).unsqueeze(1)
    delta = logp.gather(1, actions).squeeze(1) - torch.from_numpy(batch["old_logps"])
    max_abs = float(delta.abs().max())
    assert max_abs < 1e-3, f"Worker and PPO log probabilities differ by {max_abs:.6g}"
    return dict(rollout_logp_max_abs=max_abs, initial_ratio_max_abs=float((delta.exp() - 1).abs().max()),
                rollout_ent=float(entropy(logp, mask)[mask.sum(1) > 1].mean()))


def combined_ci(arms, weights):
    rng = np.random.default_rng(20261207)
    boot = np.zeros(5000)
    mean = 0.0
    for values, w in zip(arms, weights):
        a = np.asarray(values)
        boot += w * a[rng.integers(len(a), size=(len(boot), len(a)))].mean(1)
        mean += w * a.mean()
    return [float(mean), *np.quantile(boot, [0.025, 0.975]).tolist()]


def dev_compare(dev, baseline):
    dev["paired_composite_diff"] = combined_ci([a - b for a, b in zip(composite(dev), composite(baseline))], (0.55, 0.45))
    for arm in ARMS:
        net = np.asarray(dev[arm]["per_wall"])[:, 0] - np.asarray(baseline[arm]["per_wall"])[:, 0]
        dev[arm]["paired_net_diff"] = bootstrap_ci(net.tolist())
    return (dev["paired_composite_diff"][1] > 0 and
            all(dev[arm]["paired_net_diff"][0] > 0 for arm in ARMS))


def train(out, args, baseline):
    hist_path = out / "ppo_history.json"
    history = read(hist_path) if hist_path.exists() else []
    best_dev = [r for r in history if r.get("progressed")]
    best_score = best_dev[-1]["dev"]["composite"] if best_dev else baseline["composite"]
    evaluations = [r for r in history if "dev" in r]
    misses = evaluations[-1]["consecutive_dev_misses"] if evaluations else 0
    active = Path(history[-1]["model"]) if history else BASE
    if history:
        assert sha(active) == history[-1]["sha256"]
    net = load_bin(active)
    anchor = load_bin(BASE).requires_grad_(False)
    opt = torch.optim.AdamW(net.parameters(), lr=8e-5, weight_decay=1e-4)
    if history:
        opt.load_state_dict(torch.load(active.with_suffix(".pt"), map_location="cpu", weights_only=True))
    models = out / "models"
    models.mkdir(exist_ok=True)
    probe_rows = read(out / "probe.json")[1:]
    historical = Path(max(probe_rows, key=lambda row: row["composite"])["model"])
    pool = None
    assert active != BASE or not history
    try:
        for it in range(len(history) + 1, MAX_ITERS + 1):
            if misses >= 3:
                break
            previous.memory_guard(extra=512 * 1024**2)
            if pool is None:
                pool = RolloutPool(args.godot, out, args.workers)
            t0 = time.monotonic()
            torch.manual_seed(20261207 + it)
            strongest = sorted(evaluations, key=lambda r: r["dev"]["composite"], reverse=True)[:3]
            snapshots = {"historical": historical, **{f"snapshot_{r['iter']}": Path(r["model"]) for r in strongest}}
            pilot, pilot_stats = collect(pool, it, PILOT_GAMES, active, snapshots, 3.0, pilot=True)
            pilot_stats.update(verify_rollout(net, pilot, 3.0))
            temp, calibration = calibrate_temperature(net, pilot)
            del pilot
            print(f"PPO {it:02d} rollout T={temp:.4f}, pilot H={calibration['pilot_ent']:.3f}", flush=True)
            batch, stats = collect(pool, it, LEARNER_GAMES, active, snapshots, temp)
            stats.update(verify_rollout(net, batch, temp))
            rollout_sec = time.monotonic() - t0
            opt.param_groups[0]["lr"] = 8e-5 - 5e-5 * (it - 1) / (MAX_ITERS - 1)
            upd = ppo_update_v2(net, anchor, opt, batch, torch.device("cpu"), epochs=4, mb_size=2048,
                                kl_coef=0.05, ent_coef=0.003, match_rollout=True, train_temp=temp,
                                relative_scale_coef=0.06)
            del batch
            current = models / f"ppo_{it:02d}.bin"
            export_bin(net, current)
            torch.save(opt.state_dict(), current.with_suffix(".pt"))
            row = dict(iter=it, model=str(current), sha256=sha(current), temperature=temp,
                       snapshots={k: str(v) for k, v in snapshots.items()}, pilot=pilot_stats,
                       lr=opt.param_groups[0]["lr"], rollout_sec=round(rollout_sec, 2),
                       update_sec=round(time.monotonic() - t0 - rollout_sec, 2), peak_gib=pool.peak / GIB,
                       logit_rms=float(np.sqrt(upd["logit_l2"])), **stats, **calibration, **upd)
            if pool.memory_exceeded:
                raise MemoryError(f"Rollout RAM guard tripped at {pool.peak / GIB:.3f} GiB")
            if it % 4 == 0:
                pool.close()
                pool = None
                row["dev"] = dev_eval(out, current, args)
                row["dev_gate"] = dev_compare(row["dev"], baseline)
                row["progressed"] = row["dev"]["composite"] > best_score + 0.02
                if row["progressed"]:
                    best_score = row["dev"]["composite"]
                    misses = 0
                else:
                    misses += 1
                row["consecutive_dev_misses"] = misses
                evaluations.append(row)
            history.append(row)
            save_json(hist_path, history)
            if it % 4 == 0:
                report(out)
            print(f"PPO {it:02d} complete at {rollout_sec:.1f}s, H={stats['rollout_ent']:.3f}, "
                  f"logit RMS={row['logit_rms']:.2f}, max RAM={row['peak_gib']:.2f} GiB", flush=True)
            active = current
    finally:
        if pool is not None:
            pool.close()
    best = max(evaluations, key=lambda r: (r["dev_gate"], r["dev"]["composite"]))
    source = Path(best["model"])
    assert sha(source) == best["sha256"]
    picked = models / "pro_best.bin"
    shutil.copyfile(source, picked)
    selection = dict(iteration=best["iter"], last_iter=history[-1]["iter"], early_stop=misses >= 3,
                     model=str(picked), sha256=best["sha256"], dev_gate=best["dev_gate"], dev=best["dev"])
    save_json(out / "selection.json", selection)
    return selection


def protected_hashes():
    paths = [GAME_DIR / "project.godot", BASE, MASTER]
    for folder in ("src", "assets"):
        paths.extend(p for p in (GAME_DIR / folder).rglob("*") if p.is_file() and p != LIVE)
    paths.extend(GAME_DIR.rglob("*.import"))
    return {str(p.relative_to(ROOT.parents[1])): sha(p) for p in sorted(set(paths))}


def guarded_command(cmd):
    previous.memory_guard(extra=512 * 1024**2)
    child = subprocess.Popen(cmd)
    peak = 0
    try:
        while child.poll() is None:
            used, _ = previous.memory_status()
            peak = max(used, peak)
            previous.memory_guard()
            time.sleep(0.25)
    finally:
        if child.poll() is None:
            subprocess.run(["taskkill", "/PID", str(child.pid), "/T", "/F"], capture_output=True, check=False)
            child.wait(timeout=15)
    return child.returncode, peak / GIB


def formal_checks(final, baseline):
    assert all(final[a]["walls"] == baseline[a]["walls"] == 300 and final[a]["games"] == 1200 for a in ARMS)
    comparisons = compare_against(final, baseline)
    combined = combined_ci([np.subtract(final[a]["wall_net"], baseline[a]["wall_net"]) for a in ARMS], (0.5, 0.5))
    net = [comparisons[a]["net_diff"] for a in ARMS]
    checks = dict(net=all(v[0] > 0 for v in net) or (combined[1] > 0 and all(v[0] >= -0.20 and v[2] >= 0 for v in net)),
                  wins=all(comparisons[a]["win_diff_pp"][0] > 0 for a in ARMS),
                  dealin=all(comparisons[a]["dealin_diff_pp"][0] < 0 for a in ARMS),
                  audit=all(final["audit"][k] == 0 for k in AUDIT), latency=final["audit"]["avg_step_ms"] <= 45)
    return checks, combined


def finish(out, args, selection):
    model = Path(selection["model"])
    assert sha(model) == selection["sha256"] and sha(LIVE) == sha(BASE)
    manifest = out / "formal_candidate.json"
    final_path = ROOT / TAG / "summary.json"
    if manifest.exists():
        assert read(manifest) == selection
    else:
        assert not final_path.exists(), "Formal results exist without a frozen candidate"
        save_json(manifest, selection)
    project = stage_project(out, model)
    reg_dir = out / "regression"
    ref_path = ROOT / "iter2_codex_final/summary.json"
    validation = out / "validation.json"
    verification = read(validation) if validation.exists() else {}
    if not final_path.exists():
        rc, peak = guarded_command([sys.executable, "-B", "-X", "utf8", str(ROOT / "eval_pro_suite.py"),
                                    "--tag", TAG, "--walls", "300", "--audit-games", "200", "--workers", "24",
                                    "--compare-json", str(ref_path), "--project", str(project), "--godot", str(args.godot)])
        assert rc == 0 and final_path.exists(), f"Formal suite exit status {rc}"
        verification["formal_peak_gib"] = peak
        save_json(validation, verification)
    if "equivalence_error" not in verification:
        try:
            verification["equivalence_error"] = verify_model(model, 2, str(args.godot))
        except AssertionError as exc:
            verification.update(equivalence_error=None, equivalence_failure=str(exc))
        save_json(validation, verification)
    if not (reg_dir / "report.json").exists():
        _, peak = guarded_command([sys.executable, "-B", "-X", "utf8", str(project / "tools/run_checks.py"),
                                  "--godot", str(args.godot), "--timeout", "180", "--output", str(reg_dir)])
        verification["regression_peak_gib"] = peak
    regression = read(reg_dir / "report.json")
    passed = sum(s["passed"] for s in regression["suites"])
    checks, combined = formal_checks(read(final_path), read(ref_path))
    protected = protected_hashes()
    protected_match = protected == read(out / "protected_sha256.json")
    equiv_error = verification["equivalence_error"]
    checks.update(dev=selection["dev_gate"], regression=regression["passed"] and passed == len(regression["suites"]) == 78,
                  equivalence=equiv_error is not None and equiv_error < 1e-4, protected=protected_match)
    promote = all(checks.values())
    if promote:
        assert sha(model) == selection["sha256"] and sha(LIVE) == sha(BASE)
        tmp = LIVE.with_suffix(".iter4.tmp")
        tmp.write_bytes(model.read_bytes())
        tmp.replace(LIVE)
        assert sha(LIVE) == selection["sha256"]
    verification.update(promoted=promote, checks=checks, combined_net_diff=combined, regression_passed=passed,
                        regression_total=len(regression["suites"]), protected_files=len(protected), live_sha256=sha(LIVE))
    save_json(validation, verification)
    report(out)
    print("Iteration 4 acceptance", verification, flush=True)


def metrics(table):
    return f"{table['net'][0]:+.4f} / {table['win_pct'][0]:.2f}% / {table['ready_pct'][0]:.2f}% / {table['dealin_pct'][0]:.2f}%"


def ci(values):
    mean, lo, hi = values
    return f"{mean:+.4f} [{lo:+.4f}, {hi:+.4f}]"


def report(out):
    probe_rows = read(out / "probe.json")
    history = read(out / "ppo_history.json") if (out / "ppo_history.json").exists() else []
    selection = read(out / "selection.json") if (out / "selection.json").exists() else None
    verification = read(out / "validation.json") if (out / "validation.json").exists() else {}
    current_final = ROOT / TAG / "summary.json"
    sources = {"Iter 0": ROOT / "iter0_baseline/summary.json", "Iter 2": ROOT / "iter2_codex_final/summary.json",
               "Iter 3": ROOT / "iter3_codex_final/summary.json", "Iter 4": current_final}
    formal = {k: read(p) for k, p in sources.items() if p.exists()}
    rows = ["# Iteration 4 职业 AI Paired-CV PPO", "",
            "表格中的桌型指标依次为场均净分、胡牌率、叫牌率、放炮率。区间为按墙配对 bootstrap 95% 区间。", ""]
    if "promoted" in verification:
        rows += [f"**上线结果** {'已替换正式权重。' if verification['promoted'] else '继续使用 Iteration 2 权重。'}",
                 f"线上 SHA-256 `{verification['live_sha256']}`。", ""]
    if selection:
        rows += [f"冻结候选 `iter4_train/models/pro_best.bin` 来自第 {selection['iteration']} 轮，SHA-256 `{selection['sha256']}`。",
                 f"共完成 {selection['last_iter']} 轮。{'连续三次开发验证无提升，已早停。' if selection['early_stop'] else '已达到计划轮数。'}",
                 f"开发综合分差 {ci(selection['dev']['paired_composite_diff'])}。", ""]
    rows += ["## 尺度探针", "",
             "开发墙 `7500000..7500149` 与 `7600000..7600149` 各 150 副，两轮换座位合计 600 局。"
             "全部调用正式 `AiPlayer.decide` 与 Iteration 2 的 `ProSearch`。`w_logit=0.25`。", "",
             "| 来源 | 策略头倍率 | 大师桌 | 混合桌 | 开发综合分 | 决策 ms | 耗时 s |",
             "|---|---:|---|---|---:|---:|---:|"]
    for r in sorted(probe_rows, key=lambda r: (r["source"] != "Iteration 2", r["source"], r["scale"])):
        rows.append(f"| {r['source']} | ×{r['scale']} | {metrics(r['vs_master'])} | {metrics(r['vs_mixed'])} | "
                    f"{r['composite']:+.4f} | {r['avg_step_ms']:.2f} | {r['seconds']:.1f} |")
    if len(probe_rows) == 9:
        for source in ("pro_sl_iter3", "ppo_10"):
            variants = {r["scale"]: r for r in probe_rows if r["source"] == source}
            fastest = min(variants.values(), key=lambda r: r["avg_step_ms"])
            strongest = max(variants.values(), key=lambda r: r["composite"])
            rows += ["", f"`{source}` 原尺度 {variants[1]['avg_step_ms']:.2f} ms，最快 ×{fastest['scale']} "
                     f"为 {fastest['avg_step_ms']:.2f} ms。开发综合分最高的是 ×{strongest['scale']}，"
                     f"相对 Iteration 2 差值 {strongest['composite'] - probe_rows[0]['composite']:+.3f}。"]
    rows += ["", "## PPO 采样与更新", "",
             "热启动和 KL 锚均使用冻结的 Iteration 2 DXMA v2。每轮在独立训练墙校准采样温度，固定该温度采集和更新。"
             "共用牌墙和庄位的大师桌用 1 局全大师对照及 4 局单座位替换。双人组轮换全部四席，同墙两局采用不同采样种子。"
             "每轮 2,080 局 learner 按 35% / 35% / 30% 分配，另有 182 局大师对照。联盟桌约 25% 同时启用两位强敌的完整 ProSearch。"
             "本轮仅使用 `9500000+` 训练墙。回报为净分除以 20，直接放炮步减 0.14，胡牌终局加 0.04，放炮头正样本权重为 5。", "",
             "| 轮次 | 局数 | 决策 | 温度 | Pilot 熵 | 实际熵 | 初始比率最大误差 | Logit RMS | KL | CV 方差下降 | RAM GiB |",
             "|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|"]
    for r in history:
        rows.append(f"| {r['iter']} | {r['games']} | {r['decisions']} | {r['temperature']:.4f} | {r['pilot_ent']:.3f} | "
                    f"{r['rollout_ent']:.3f} | {r['initial_ratio_max_abs']:.2e} | {r['logit_rms']:.2f} | {r['kl']:.4f} | "
                    f"{r['cv_var_red_pct']:.2f}% | {r['peak_gib']:.2f} |")
    rows += ["", f"累计 PPO {sum(r['games'] for r in history):,} 局，含对照。"
             f"独立温度校准 {sum(r['pilot']['games'] for r in history):,} 局。"
             f"采样 {sum(r['rollout_sec'] for r in history):.1f}s，更新 {sum(r['update_sec'] for r in history):.1f}s。",
             "", "## 开发择优", "",
             "综合分为 55% 大师桌与 45% 混合桌的加权平均。每桌为净分加 0.05 倍胡牌百分数，减 0.10 倍放炮百分数。"
             "综合分提高超过 0.02 计作一次进展。开发门槛要求综合差 95% 区间下限为正，两桌净分均值差也为正。", "",
             "| 轮次 | 大师桌 | 混合桌 | 综合分 | 配对综合差 [95% CI] | 开发门槛 | 连续未提升 |",
             "|---:|---|---|---:|---|---|---:|"]
    for r in [dict(iter=0, dev=probe_rows[0])] + [r for r in history if "dev" in r]:
        d = r["dev"]
        rows.append(f"| {r['iter']} | {metrics(d['vs_master'])} | {metrics(d['vs_mixed'])} | {d['composite']:+.4f} | "
                    f"{ci(d.get('paired_composite_diff', [0, 0, 0]))} | {r.get('dev_gate', '基线')} | "
                    f"{r.get('consecutive_dev_misses', 0)} |")
    rows += ["", "## 正式 300 副墙对比", "",
             "正式墙两桌各 1,200 局，另用 200 局职业自对弈审计。审计依次为孤张拆顺、冲杠鸡拆组、向听倒退。", "",
             "| 版本 | 大师桌 | 混合桌 | 审计 | 平均决策 ms |",
             "|---|---|---|---|---:|"]
    for label, r in formal.items():
        counts = " / ".join(str(r["audit"][k]) for k in AUDIT)
        rows.append(f"| {label} | {metrics(r['vs_master'])} | {metrics(r['vs_mixed'])} | {counts} | {r['audit']['avg_step_ms']:.3f} |")
    if "Iter 4" in formal:
        rows += ["", "| 相对版本 | 桌型 | 净分差 | 胡牌差 pp | 叫牌差 pp | 放炮差 pp |", "|---|---|---|---|---|---|"]
        for label in ("Iter 0", "Iter 2", "Iter 3"):
            for arm, v in compare_against(formal["Iter 4"], formal[label]).items():
                rows.append(f"| {label} | {'大师' if arm == 'vs_master' else '混合'} | " + " | ".join(ci(x) for x in v.values()) + " |")
    if "checks" in verification:
        error = verification["equivalence_error"]
        equiv = f"最大绝对误差 `{error:.3e}`" if error is not None else verification["equivalence_failure"]
        rows += ["", f"相对 Iteration 2 的两桌等权净分差 {ci(verification['combined_net_diff'])}。",
                 "净分通过条件为两桌均值同升，或两桌等权净分差下限大于零且单桌跌幅不超过 0.20 分、无显著下跌。"
                 "两桌分别要求胡牌率上升、放炮率下降。审计三项均须为零，平均耗时上限 45 ms。", "",
                 "门槛结果 " + "，".join(f"`{k}` {'通过' if v else '未通过'}" for k, v in verification["checks"].items()) + "。",
                 f"数值等价 {equiv}，回归 "
                 f"**{verification['regression_passed']}/{verification['regression_total']}**，受保护文件 {verification['protected_files']:,} 项。", ""]
    rows += ["", "[探针明细](iter4_train/probe.json) · [PPO 明细](iter4_train/ppo_history.json) · "
             "[冻结候选](iter4_train/selection.json) · [正式验收](iter4_codex_final/summary.json) · "
             "[全量回归](iter4_train/regression/report.json)", ""]
    report_path = ROOT / "iter4_codex_summary.md"
    tmp = report_path.with_suffix(".tmp")
    tmp.write_text("\n".join(rows), encoding="utf-8")
    tmp.replace(report_path)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--godot", required=True, type=Path)
    p.add_argument("--device", required=True, choices=["cpu"])
    p.add_argument("--workers", default=24, type=int, choices=range(1, 25))
    p.add_argument("--out", default=ROOT / "iter4_train", type=Path)
    p.add_argument("--probe-only", action="store_true")
    args = p.parse_args()
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    torch.set_num_threads(16)
    os.environ["APPDATA"] = str(out / "userdata")
    os.environ["HF_HOME"] = str(out / "hf_cache")
    tempfile.tempdir = str(out)
    assert sha(LIVE) == sha(BASE)
    assert sha(SEARCH) == (ROOT / "iter2_final_source_sha256.txt").read_text(encoding="utf-8-sig").strip().lower()
    assert sha(GAME_DIR / "assets/ai/master_policy_v1.bin") == sha(MASTER)
    manifest = out / "protected_sha256.json"
    protected = protected_hashes()
    if manifest.exists():
        assert read(manifest) == protected
    else:
        save_json(manifest, protected)
    baseline = probe(out, args)
    report(out)
    if not args.probe_only:
        selection_path = out / "selection.json"
        selection = read(selection_path) if selection_path.exists() else train(out, args, baseline)
        report(out)
        finish(out, args, selection)


if __name__ == "__main__":
    main()
