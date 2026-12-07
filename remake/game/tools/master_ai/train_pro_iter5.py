"""Zero-init DXMA v3 CPU PPO with paired-wall development and release checks."""
import argparse
import gzip
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
import time

import numpy as np
import torch

import train_pro_iter3 as runtime
from train_pro_iter3 import BASE, DEV_STARTS, GAME_DIR, MASTER, ROOT, SEARCH, check_games, save_json, sha
from train_pro_iter4 import (
    ARMS, AUDIT, GIB, LIVE, RolloutPool, calibrate_temperature, ci, combined_ci,
    guarded_command, metrics, protected_hashes, read, stage_project, verify_rollout,
    bootstrap_ci, build_arm_deals, compare_against, run_deals,
)
from master_net import ACTION_DIM_V3, expand_v2_to_v3, export_bin, load_bin
from train_ppo_v2 import FIXED_OPPONENTS, pack_ppo_v2_batch, ppo_update_v2
from verify_equiv import verify_model, verify_zero_init


TAG = "iter5_codex_final"
OUT = ROOT / "iter5_train"
HISTORICAL = ROOT / "iter4_train/models/pro_best.bin"
REFERENCE = ROOT / "iter2_codex_final/summary.json"
TRAIN_START = 9_700_000
DEV_WALLS = 200
MAX_ROUNDS = 20
TRAIN_TABLES = (824, 720, 512)
PILOT_TABLES = (32, 28, 20)
DEV_WEIGHTS = (0.55, 0.45)
SHARED = ("ProFeatures.gd", "MasterPolicy.gd", "AiPlayer.gd", "AiTeaching.gd")
FEATURES = GAME_DIR / "src/ai/ProFeatures.gd"


def plan_round(round_number, pilot):
    master_tables, league_tables, style_tables = PILOT_TABLES if pilot else TRAIN_TABLES
    first = TRAIN_START + (round_number - 1) * 2048
    start = first if pilot else first + 100
    rng = np.random.default_rng(start)
    deals = []
    strong = set(rng.choice(league_tables // 2, size=round(league_tables // 2 * 0.4), replace=False))
    for group, walls in (("master", master_tables // 4), ("league", league_tables // 2), ("styles", style_tables // 2)):
        for offset in range(walls):
            dealer = start % 4
            if group == "master":
                reference = ["master_v1"] * 4
                tables = [("ref", reference)] + [
                    ("cand", reference[:s] + ["pro"] + reference[s + 1:]) for s in range(4)
                ]
            else:
                if group == "league":
                    one, two = ("baseline_search", "historical_search") if offset in strong else ("baseline", "historical")
                else:
                    one, two = map(str, rng.choice(FIXED_OPPONENTS, size=2, replace=False))
                if start % 2:
                    one, two = two, one
                tables = [("dup_a", ["pro", one, "pro", two]), ("dup_b", [one, "pro", two, "pro"])]
            for leg, (arm, roles) in enumerate(tables):
                deals.append(dict(wall_seed=start, dealer=dealer, roles=roles, pair_id=start,
                                  pair_arm=arm, rng_seed=start * 41 + leg))
            start += 1
    assert len(deals) == sum((master_tables, league_tables, style_tables)) + master_tables // 4
    assert start <= first + (100 if pilot else 2048)
    return deals


def collect(pool, directory, round_number, active, temperature, *, pilot=False):
    deals = plan_round(round_number, pilot)
    models = {"master_v1": MASTER, "pro": active, "baseline": BASE, "historical": HISTORICAL,
              "baseline_search": BASE, "historical_search": HISTORICAL}
    archive = directory / f"round_{round_number:02d}{'_pilot' if pilot else ''}.jsonl.gz"
    config = dict(temperature=temperature, features_sha256=sha(FEATURES),
                  models={role: sha(model) for role, model in models.items()})
    if archive.exists():
        with gzip.open(archive, "rt", encoding="utf-8") as stream:
            assert json.loads(next(stream)) == config
            games = [json.loads(line) for line in stream]
    else:
        games = pool.run_deals(deals, models, collect_samples=True, record_roles=["pro"], explore=True,
                               explore_roles=["pro"], temperature=temperature, feature_version=3,
                               pro_search_roles=["baseline_search", "historical_search"],
                               pro_search_cfg={"w_logit": 0.25}, chunk_size=6)
    check_games(deals, games)
    if not archive.exists():
        tmp = archive.with_suffix(".tmp")
        with gzip.open(tmp, "wt", encoding="utf-8", compresslevel=1) as stream:
            stream.write(json.dumps(config) + "\n")
            for game in games:
                stream.write(json.dumps(game, separators=(",", ":")) + "\n")
        tmp.replace(archive)
    batch, stats = pack_ppo_v2_batch(games, use_paired_cv=True, direct_dealin_penalty=0.28,
                                    win_bonus=0.04, compact=True, action_dim=ACTION_DIM_V3)
    seats = [(g, s) for g in games for s, role in enumerate(g["roles"]) if role == "pro"]
    assert len(batch["actions"]) == sum(len(g["samples"][s]) for g, s in seats)
    assert int(batch["d_ins"].sum()) == sum(g["dealt_in"][s] for g, s in seats)
    return batch, dict(stats, games=len(games), learner_games=sum(d["pair_arm"] != "ref" for d in deals),
                       learner_seats=len(seats), search_games=sum("baseline_search" in d["roles"] for d in deals),
                       first_wall=deals[0]["wall_seed"], last_wall=deals[-1]["wall_seed"],
                       win_pct=100 * sum(g["wins"][s] for g, s in seats) / len(seats),
                       dealin_pct=100 * sum(g["dealt_in"][s] for g, s in seats) / len(seats),
                       decisions=len(batch["actions"]), direct_dealins=int(batch["d_ins"].sum()))


def dev_scores(result, arm):
    return np.asarray(result[arm]["per_wall"]) @ [1.0, 0.05, 0.0, -0.10]


def dev_eval(folder, model, project, godot, workers):
    result = dict(model=str(model), sha256=sha(model), w_logit=0.25)
    start_time = time.monotonic()
    total_us = steps = 0
    for (arm, opponents), start in zip(ARMS.items(), DEV_STARTS):
        deals = build_arm_deals(start, DEV_WALLS, opponents, "pro")
        games, audit = run_deals(deals, folder / arm, workers, project=str(project), godot=str(godot))
        check_games(deals, games, samples=False)
        per_seat = []
        for g in games:
            s = g["dealer"]
            per_seat.append([g["deltas"][s], 100 * g["wins"][s], 100 * (g["ready_turns"][s] >= 0), 100 * g["dealt_in"][s]])
        per_wall = np.asarray(per_seat).reshape(DEV_WALLS, 4, 4).mean(axis=1)
        stats = {key: bootstrap_ci(a.tolist()) for key, a in zip(("net", "win_pct", "ready_pct", "dealin_pct"), per_wall.T)}
        result[arm] = dict(stats, per_wall=per_wall.tolist(), walls=DEV_WALLS, games=len(games),
                           wall_range=[start, start + DEV_WALLS - 1])
        total_us += audit["pro_step_usec_sum"]
        steps += audit["pro_step_count"]
    result["avg_step_ms"] = total_us / steps / 1000
    result["seconds"] = time.monotonic() - start_time
    result["composite"] = sum(weight * dev_scores(result, arm).mean() for weight, arm in zip(DEV_WEIGHTS, ARMS))
    save_json(folder / "summary.json", result)
    print(f"Dev {model.name}: {result['composite']:+.4f}, {result['avg_step_ms']:.2f} ms", flush=True)


def evaluate_dev(args, model, label):
    folder = args.out / "dev" / label
    folder.mkdir(parents=True, exist_ok=True)
    summary = folder / "summary.json"
    if not summary.exists():
        project = stage_project(args.out, model)
        command = [sys.executable, "-B", "-X", "utf8", __file__, "--device", "cpu",
                   "--godot", str(args.godot), "--workers", str(args.workers), "--out", str(args.out),
                   "--dev-model", str(model), "--dev-label", label, "--dev-project", str(project)]
        rc, peak = guarded_command(command)
        assert rc == 0, f"Development evaluation exited with {rc}"
        save_json(summary, dict(read(summary), peak_gib=peak))
    data = read(summary)
    assert data["sha256"] == sha(model)
    return data


def preflight(args):
    model = args.out / "models/pro_v3_init.bin"
    evidence = args.out / "preflight.json"
    if not evidence.exists():
        expand_v2_to_v3(BASE, model)
        project = stage_project(args.out, model)
        equivalents = {f"v{v}": verify_model(path, v, str(args.godot), project)
                       for v, path in ((1, MASTER), (2, BASE), (3, model))}
        zero = verify_zero_init(BASE, model, str(args.godot), project, args.out / "zero_init_positions.json")
        save_json(evidence, dict(sha256=sha(model), base_sha256=sha(BASE), features_sha256=sha(FEATURES),
                                 binaries=equivalents, zero_init=zero))
    record = read(evidence)
    assert record["sha256"] == sha(model) and record["features_sha256"] == sha(FEATURES)
    assert sha(args.out / "project/remake/game/src/ai/ProFeatures.gd") == record["features_sha256"]
    return model


def train(args, init):
    out = args.out
    hist_file = out / "ppo_history.json"
    history = read(hist_file) if hist_file.exists() else []
    baseline = evaluate_dev(args, BASE, "baseline")
    evaluations = [r for r in history if "dev" in r]
    best_score = max([baseline["composite"], *(r["dev"]["composite"] for r in evaluations)])
    misses = evaluations[-1]["misses"] if evaluations else 0
    active = Path(history[-1]["model"]) if history else init
    if history:
        assert sha(active) == history[-1]["sha256"]
    net = load_bin(active)
    anchor = load_bin(init).requires_grad_(False)
    opt = torch.optim.AdamW([
        {"params": [p for name, p in net.named_parameters() if name.split(".")[0] in ("fc_a", "fc_2", "fc_out")]},
        {"params": [p for name, p in net.named_parameters() if name.split(".")[0] in ("fc_in", "fc_res", "fc_res2", "fc_g", "fc_v")]},
    ], lr=8e-5, weight_decay=1e-4)
    assert sum(len(g["params"]) for g in opt.param_groups) == len(list(net.parameters()))
    if history:
        opt.load_state_dict(torch.load(active.with_suffix(".pt"), map_location="cpu", weights_only=True))
    directory = out / "rollouts"
    directory.mkdir(exist_ok=True)
    pool = None
    try:
        for number in range(len(history) + 1, MAX_ROUNDS + 1):
            if misses >= 3:
                break
            runtime.memory_guard(extra=512 * 1024**2)
            if pool is None:
                pool = RolloutPool(args.godot, out, args.workers)
            start = time.monotonic()
            torch.manual_seed(20261207 + number)
            pilot, pilot_stats = collect(pool, directory, number, active, 3.0, pilot=True)
            pilot_stats.update(verify_rollout(net, pilot, 3.0))
            temp, calibration = calibrate_temperature(net, pilot)
            del pilot
            print(f"PPO {number:02d} rollout T={temp:.4f}, pilot H={calibration['pilot_ent']:.3f}", flush=True)
            batch, stats = collect(pool, directory, number, active, temp)
            stats.update(verify_rollout(net, batch, temp))
            assert max(stats["initial_ratio_max_abs"], pilot_stats["initial_ratio_max_abs"]) < 1e-3
            rollout_sec = time.monotonic() - start
            fraction = (number - 1) / (MAX_ROUNDS - 1)
            head_lr = 8e-5 - 6e-5 * fraction
            trunk_lr = 1.2e-5 - 9e-6 * fraction
            kl_coef = 0.04 - 0.015 * fraction
            opt.param_groups[0]["lr"], opt.param_groups[1]["lr"] = head_lr, trunk_lr
            upd = ppo_update_v2(net, anchor, opt, batch, torch.device("cpu"), epochs=4, mb_size=2048,
                                kl_coef=kl_coef, ent_coef=0.003, match_rollout=True, train_temp=temp,
                                relative_scale_coef=0.06, dealin_pos_weight=6.0)
            del batch
            rms = float(np.sqrt(upd["logit_l2"]))
            assert 105 <= rms <= 120, f"Out-of-range logit RMS {rms:.4f}"
            if pool.memory_exceeded:
                raise MemoryError(f"Rollout RAM guard tripped at {pool.peak / GIB:.3f} GiB")
            model = out / "models" / f"ppo_{number:02d}.bin"
            export_bin(net, model)
            torch.save(opt.state_dict(), model.with_suffix(".pt"))
            row = dict(round=number, model=str(model), sha256=sha(model), pilot=pilot_stats,
                       temperature=temp, head_lr=head_lr, trunk_lr=trunk_lr, kl_coef=kl_coef,
                       rollout_seconds=rollout_sec, update_seconds=time.monotonic() - start - rollout_sec,
                       peak_gib=pool.peak / GIB, logit_rms=rms, **stats, **calibration, **upd)
            if number % 4 == 0:
                pool.close()
                pool = None
                dev = evaluate_dev(args, model, f"round_{number:02d}")
                dev["paired_composite_diff"] = combined_ci(
                    [dev_scores(dev, arm) - dev_scores(baseline, arm) for arm in ARMS], DEV_WEIGHTS)
                misses = 0 if dev["composite"] > best_score + 1e-9 else misses + 1
                best_score = max(best_score, dev["composite"])
                row.update(dev=dev, misses=misses)
                evaluations.append(row)
            history.append(row)
            save_json(hist_file, history)
            print(f"PPO {number:02d} done in {rollout_sec:.1f}s, ratio Δ={stats['initial_ratio_max_abs']:.3g}, "
                  f"RMS={rms:.2f}, RAM={row['peak_gib']:.2f} GiB", flush=True)
            active = model
            if number % 4 == 0:
                report(out)
    finally:
        if pool is not None:
            pool.close()
    best = max(evaluations, key=lambda row: row["dev"]["composite"])
    assert sha(Path(best["model"])) == best["sha256"]
    picked = out / "models/pro_best.bin"
    shutil.copyfile(best["model"], picked)
    last_round = history[-1]["round"]
    selection = dict(round=best["round"], last_round=last_round, early_stop=misses >= 3 and last_round < MAX_ROUNDS,
                     model=str(picked), sha256=sha(picked), dev=best["dev"])
    save_json(out / "selection.json", selection)
    return selection


def protected():
    editable = {str((GAME_DIR / "src/ai" / name).relative_to(ROOT.parents[1])) for name in SHARED}
    keep = {key: value for key, value in protected_hashes().items() if key not in editable}
    return dict(keep, historical=sha(HISTORICAL), formal_reference=sha(REFERENCE))


def formal_gates(final, baseline):
    assert all(final[a]["walls"] == baseline[a]["walls"] == 300 and final[a]["games"] == baseline[a]["games"] == 1200 for a in ARMS)
    paired = compare_against(final, baseline)
    differences = {k: [np.subtract(final[a][f"wall_{k}"], baseline[a][f"wall_{k}"]) for a in ARMS]
                   for k in ("net", "win", "dealin")}
    means = {k: [float(d.mean()) for d in arms] for k, arms in differences.items()}
    combined = {k: combined_ci(value, (0.5, 0.5)) for k, value in differences.items()}
    checks = {
        "net": all(v > 0 for v in means["net"]) or (combined["net"][1] > 0 and all(
            means["net"][i] >= -0.20 and paired[arm]["net_diff"][2] >= 0 for i, arm in enumerate(ARMS))),
        "win": all(v >= 0 for v in means["win"]) and combined["win"][0] > 0,
        "dealin": all(v < 0 for v in means["dealin"]) or (combined["dealin"][2] < 0 and means["dealin"][0] <= 0),
        "audit": all(final["audit"][name] == 0 for name in AUDIT),
        "latency": final["audit"]["avg_step_ms"] <= 45,
    }
    return checks, combined, paired


def finish(args, selection):
    out = args.out
    model = Path(selection["model"])
    assert sha(model) == selection["sha256"]
    final_file = ROOT / TAG / "summary.json"
    verification = out / "validation.json"
    manifest = out / "formal_candidate.json"
    if not manifest.exists():
        assert not final_file.exists(), "Formal results exist without an associated candidate"
        save_json(manifest, selection)
    assert read(manifest) == selection
    project = stage_project(out, model)
    result = read(verification) if verification.exists() else {}
    live_hash = sha(LIVE)
    prior_checks = result.get("checks", {})
    assert live_hash == sha(BASE) or (live_hash == selection["sha256"] and prior_checks and all(prior_checks.values()))
    if not final_file.exists():
        rc, peak = guarded_command([sys.executable, "-B", "-X", "utf8", str(ROOT / "eval_pro_suite.py"),
                                    "--tag", TAG, "--walls", "300", "--audit-games", "200", "--workers", "24",
                                    "--compare-json", str(REFERENCE), "--project", str(project), "--godot", str(args.godot)])
        assert rc == 0 and final_file.exists(), f"Formal evaluation exited with {rc}"
        result["formal_peak_gib"] = peak
        save_json(verification, result)
    if "candidate_equiv" not in result:
        try:
            result["candidate_equiv"] = verify_model(model, 3, str(args.godot), project)
        except AssertionError as error:
            result.update(candidate_equiv=None, candidate_equiv_failure=str(error))
        save_json(verification, result)
    regression = out / "regression"
    if not (regression / "report.json").exists():
        rc, peak = guarded_command([sys.executable, "-B", "-X", "utf8", str(project / "tools/run_checks.py"),
                                    "--godot", str(args.godot), "--timeout", "180", "--output", str(regression)])
        assert (regression / "report.json").exists(), f"Regression exited with {rc}"
        result["regression_peak_gib"] = peak
        save_json(verification, result)
    reg = read(regression / "report.json")
    count = sum(s["passed"] for s in reg["suites"])
    gates, combined, paired = formal_gates(read(final_file), read(REFERENCE))
    gates.update(regression=reg["passed"] and count == len(reg["suites"]) == 78,
                 equivalence=result["candidate_equiv"] is not None and result["candidate_equiv"] < 1e-4,
                 protected=protected() == read(out / "protected_sha256.json"))
    result.update(checks=gates, combined=combined, paired=paired, regression_passed=count, regression_total=len(reg["suites"]))
    save_json(verification, result)
    promote = all(gates.values())
    if promote and sha(LIVE) != selection["sha256"]:
        assert sha(LIVE) == sha(BASE) and sha(model) == selection["sha256"]
        candidate = LIVE.with_suffix(".iter5.tmp")
        candidate.write_bytes(model.read_bytes())
        candidate.replace(LIVE)
        assert sha(LIVE) == selection["sha256"]
    result.update(promoted=promote, live_sha256=sha(LIVE))
    save_json(verification, result)
    print("Iteration 5 acceptance:", result, flush=True)


def report(out):
    path = ROOT / "iter5_codex_summary.md"
    pre = read(out / "preflight.json")
    history_file = out / "ppo_history.json"
    selection_file = out / "selection.json"
    validation_file = out / "validation.json"
    baseline_file = out / "dev/baseline/summary.json"
    final_file = ROOT / TAG / "summary.json"
    rows = ["# Iteration 5 DXMA v3 职业 AI", "",
            "## 实验设置", "",
            "- 状态 230 维，动作从 36 维扩展到 44 维，新增 768 个参数（3,072 字节）。从冻结的 Iteration 2 v2 逐字节复制共有权重，新增列置零。",
            "- 同向听组进张完全并列时按公式取 0，退向听取 −0.5。危险度使用公开副露、弃牌、报听和可见张数。对手曾打同张时使用精排已有的 0.15 风险折扣。冲锋鸡 EV 使用现行结算单价，叫牌概率用当前进张率的二项分布尾部近似，流局与对手叫牌概率为估计值。",
            "- 24 个 Godot worker，PyTorch CPU 16 线程，内存上限 15 GiB。PPO 回报为净分/20，直接放炮步 −0.28，胡牌 +0.04，风险头正样本权重 6。",
            "- 每轮 2,262 局，含 206 局全大师对照。其余按 824 / 720 / 512 分给大师、联盟和风格桌。联盟按墙精确抽取 40% 启用两位对手的完整 ProSearch，历史对手用 Iteration 4 最佳快照。",
            "- 校准和训练仅用 9700000+，每轮校准 88 局。开发墙 7500000..7500199 和 7600000..7600199，各 800 局。",
            "- 开发评分使用 55% 大师桌与 45% 混合桌，桌内净分加 0.05 × 胡牌百分点、减 0.10 × 放炮百分点。每 4 轮评测，连续 3 次未超过此前最高分即早停，从训练快照中按开发评分择优。",
            "- 正式净分备用门禁要求等权配对 95% 区间下限大于零，任一桌的均值下降最多 0.20 分且区间上限覆盖零。两桌胡牌率均须持平或上升且总体上升。放炮备用门禁要求合并区间上限低于零，大师桌不超过 Iteration 2 实测值。",
            "", "## 零初始化与兼容性", "",
            f"- 初始 v3 SHA-256 为 {pre['sha256']}。",
            f"- {pre['zero_init']['positions']} 个实际对局局面，共 {pre['zero_init']['candidates']} 个合法动作，覆盖 {', '.join(pre['zero_init']['phases'])} 阶段。",
            *[f"- {key} 最大绝对误差为 {max(value.values()):.3e}。" for key, value in pre["zero_init"]["max_abs"].items()],
            *[f"- verify_equiv.py {key} 最大绝对误差为 {value:.3e}。" for key, value in pre["binaries"].items()]]
    history = read(history_file) if history_file.exists() else []
    rows += ["", "## PPO 训练", "",
             "| 轮次 | 局数 | 决策数 | 温度 | ratio 初始最大误差 | Logit RMS | KL | CV 降方差 | RAM GiB |",
             "|---:|---:|---:|---:|---:|---:|---:|---:|---:|"]
    for r in history:
        rows.append(f"| {r['round']} | {r['games']} | {r['decisions']} | {r['temperature']:.4f} | "
                    f"{r['initial_ratio_max_abs']:.2e} | {r['logit_rms']:.2f} | {r['kl']:.4f} | "
                    f"{r['cv_var_red_pct']:.2f}% | {r['peak_gib']:.2f} |")
    rows += ["", f"累计训练 {sum(r['games'] for r in history):,} 局（含对照），记录 {sum(r['decisions'] for r in history):,} 个训练决策，另有 {sum(r['pilot']['games'] for r in history):,} 局温度校准。"]
    if history:
        ratio = max(max(r["initial_ratio_max_abs"], r["pilot"]["initial_ratio_max_abs"]) for r in history)
        rms = [r["logit_rms"] for r in history]
        rows += [f"含校准的初始比率最大误差为 {ratio:.3e}，Logit RMS 范围为 {min(rms):.2f} 至 {max(rms):.2f}，"
                 f"训练内存峰值为 {max(r['peak_gib'] for r in history):.2f} GiB。"]
    rows += ["", "## 开发验证", "",
             "桌内指标依次为场均净分、胡牌率、叫牌率、放炮率。区间为按墙配对 bootstrap 95% 区间。",
             "", "| 轮次 | 大师桌 | 混合桌 | 开发评分 | 相对冻结基线 | 连续未提升 |",
             "|---:|---|---|---:|---|---:|"]
    evaluations = [dict(round=0, dev=read(baseline_file), misses=0)] if baseline_file.exists() else []
    evaluations.extend(r for r in history if "dev" in r)
    for r in evaluations:
        d = r["dev"]
        rows.append(f"| {r['round']} | {metrics(d['vs_master'])} | {metrics(d['vs_mixed'])} | "
                    f"{d['composite']:+.4f} | {ci(d.get('paired_composite_diff', [0, 0, 0]))} | {r['misses']} |")
    if selection_file.exists():
        s = read(selection_file)
        stop = "连续 3 次验证无提升，已早停" if s["early_stop"] else "已完成计划轮数"
        if not s["early_stop"] and history and history[-1].get("misses", 0) >= 3:
            stop += "，最后一次验证同时达到连续 3 次未提升"
        rows += ["", f"第 {s['round']} 轮当选，共训练 {s['last_round']} 轮。{stop}。候选 SHA-256 为 {s['sha256']}。"]
    if final_file.exists():
        final, ref = read(final_file), read(REFERENCE)
        rows += ["", "## 300 副正式墙", "",
                 "| 版本 | 大师桌 | 混合桌 | 审计 | 平均 ms |", "|---|---|---|---|---:|"]
        for label, data in (("Iteration 2", ref), ("Iteration 5", final)):
            audit = " / ".join(str(data["audit"][n]) for n in AUDIT)
            rows.append(f"| {label} | {metrics(data['vs_master'])} | {metrics(data['vs_mixed'])} | {audit} | {data['audit']['avg_step_ms']:.3f} |")
        rows += ["", f"45 ms 门槛按审计中的平均决策耗时计算，候选审计记录 {final['audit']['pro_step_count']:,} 次决策。"
                 f"观测最大单步耗时为 {final['audit']['max_step_ms']:.3f} ms，Iteration 2 为 {ref['audit']['max_step_ms']:.3f} ms。"]
        rows += ["", "| 正式桌 | 净分差 | 胡牌差 pp | 叫牌差 pp | 放炮差 pp |", "|---|---|---|---|---|"]
        for arm, diffs in compare_against(final, ref).items():
            label = "大师" if arm == "vs_master" else "混合"
            rows.append(f"| {label} | " + " | ".join(ci(values) for values in diffs.values()) + " |")
    if validation_file.exists():
        v = read(validation_file)
        if "promoted" in v:
            equiv = f"{v['candidate_equiv']:.3e}" if v["candidate_equiv"] is not None else "未通过"
            rows += ["", "## 上线门禁", "", "线上模型已替换为 v3。" if v["promoted"] else "线上模型继续使用冻结的 Iteration 2 v2。",
                     f"线上 SHA-256 为 {v['live_sha256']}。",
                     f"等权净分差 {ci(v['combined']['net'])}，胡牌差 {ci(v['combined']['win'])} pp，放炮差 {ci(v['combined']['dealin'])} pp。",
                     "门禁结果为 " + "，".join(f"{k} {'通过' if val else '未通过'}" for k, val in v["checks"].items()) + "。",
                     f"全量回归 **{v['regression_passed']}/{v['regression_total']}**。候选跨引擎最大绝对误差为 {equiv}。"]
    rows += ["", "[预检](iter5_train/preflight.json) · [50 局面数据](iter5_train/zero_init_positions.json) · "
             "[PPO 逐轮记录](iter5_train/ppo_history.json) · [原始轨迹](iter5_train/rollouts/) · "
             "[候选权重](iter5_train/models/pro_best.bin) · [择优记录](iter5_train/selection.json) · [正式评测](iter5_codex_final/summary.json) · "
             "[上线门禁](iter5_train/validation.json) · [全量回归](iter5_train/regression/report.json)", ""]
    if (ROOT / "iter5_v3_smoke").exists():
        rows += ["初版危险度将对手曾打过的同一张牌风险归零。核对点炮规则后停止试跑并从零初始化重跑，试跑模型和样本留档，未进入择优和正式验收。",
                 "", "[试跑日志](iter5_v3_smoke/run.log)", ""]
    tmp = path.with_suffix(".tmp")
    tmp.write_text("\n".join(rows), encoding="utf-8")
    tmp.replace(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", type=Path, required=True)
    parser.add_argument("--device", choices=["cpu"], required=True)
    parser.add_argument("--workers", type=int, choices=range(1, 25), default=24)
    parser.add_argument("--out", type=Path, default=OUT)
    parser.add_argument("--preflight-only", action="store_true")
    parser.add_argument("--dev-model", type=Path, help=argparse.SUPPRESS)
    parser.add_argument("--dev-label", help=argparse.SUPPRESS)
    parser.add_argument("--dev-project", type=Path, help=argparse.SUPPRESS)
    args = parser.parse_args()
    args.out = args.out.resolve()
    args.out.mkdir(parents=True, exist_ok=True)
    os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
    os.environ["APPDATA"] = str(args.out / "userdata")
    os.environ["HF_HOME"] = str(args.out / "hf_cache")
    tempfile.tempdir = str(args.out)
    runtime.MEMORY_CEILING = 15 * GIB
    if args.dev_model:
        dev_eval(args.out / "dev" / args.dev_label, args.dev_model, args.dev_project, args.godot, args.workers)
        return
    torch.set_num_threads(16)
    assert sha(SEARCH) == (ROOT / "iter2_final_source_sha256.txt").read_text(encoding="utf-8-sig").strip().lower()
    assert sha(GAME_DIR / "assets/ai/master_policy_v1.bin") == sha(MASTER)
    protection = args.out / "protected_sha256.json"
    if protection.exists():
        assert protected() == read(protection)
    else:
        save_json(protection, protected())
    selection_file = args.out / "selection.json"
    if not selection_file.exists():
        assert sha(LIVE) == sha(BASE)
    init = preflight(args)
    report(args.out)
    if not args.preflight_only:
        selection = read(selection_file) if selection_file.exists() else train(args, init)
        report(args.out)
        finish(args, selection)
        report(args.out)


if __name__ == "__main__":
    main()
