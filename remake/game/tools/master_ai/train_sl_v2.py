"""Phase 1 (Pro v2): Train MasterNetV2 (230/36, 2 residual blocks) on RTX 5060 CUDA."""
from pathlib import Path
import argparse
import json
import numpy as np
import torch
import torch.nn.functional as F
from torch.utils.data import DataLoader, TensorDataset

from master_net import NET_SCALE_POINTS, MasterNetV2, export_bin
from master_rollout import GodotBatchPool
from eval_paired import evaluate_vs_opponents
from verify_equiv import verify_model


def train_sl_v2(npz_path: Path, model_dir: Path, epochs: int = 15, batch_size: int = 1024, lr: float = 1.5e-3) -> Path:
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"Training Pro v2 SL on device={device} from {npz_path}", flush=True)
    data = np.load(npz_path)
    n = len(data["actions"])
    perm = np.random.default_rng(20261202).permutation(n)
    val_n = max(2000, n // 20)
    val_ix, tr_ix = perm[:val_n], perm[val_n:]

    def make_loader(ix, shuffle):
        ds = TensorDataset(
            torch.from_numpy(data["states"][ix]),
            torch.from_numpy(data["cands"][ix]),
            torch.from_numpy(data["masks"][ix]),
            torch.from_numpy(data["actions"][ix]),
            torch.from_numpy(data["round_nets"][ix] / NET_SCALE_POINTS),
            torch.from_numpy(data["reached_ready"][ix]),
            torch.from_numpy(data["direct_dealin"][ix]),
            torch.from_numpy(data["weights"][ix]),
        )
        return DataLoader(ds, batch_size=batch_size, shuffle=shuffle, pin_memory=(device.type == "cuda"))

    tr_loader = make_loader(tr_ix, True)
    val_loader = make_loader(val_ix, False)

    torch.manual_seed(42)
    net = MasterNetV2().to(device)
    print(f"MasterNetV2 params={sum(p.numel() for p in net.parameters()):,}", flush=True)
    opt = torch.optim.AdamW(net.parameters(), lr=lr, weight_decay=1e-4)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=epochs, eta_min=1e-4)

    model_dir.mkdir(parents=True, exist_ok=True)
    best_val = 1e9
    best_pt = model_dir / "sl_v2_best.pt"
    best_bin = model_dir / "sl_v2_best.bin"

    for ep in range(1, epochs + 1):
        net.train()
        tr_loss = 0.0
        tr_acc = 0
        tr_cnt = 0
        for st, cf, msk, act, r_net, r_ready, d_in, w in tr_loader:
            st = st.to(device, non_blocking=True)
            cf = cf.to(device, non_blocking=True)
            msk = msk.to(device, non_blocking=True)
            act = act.to(device, non_blocking=True)
            r_net = r_net.to(device, non_blocking=True)
            r_ready = r_ready.to(device, non_blocking=True)
            d_in = d_in.to(device, non_blocking=True)
            w = w.to(device, non_blocking=True)

            out, v_pred = net(st, cf)
            logits = out[:, :, 0].masked_fill(~msk, -1e9)
            ce = F.cross_entropy(logits, act, reduction="none")
            loss_pi = (ce * w).mean()

            b_ix = torch.arange(len(act), device=device)
            chosen_out = out[b_ix, act]
            loss_v = 0.30 * F.smooth_l1_loss(v_pred, r_net)
            loss_q = 0.25 * F.smooth_l1_loss(chosen_out[:, 1], r_net)
            loss_rdy = 0.20 * F.binary_cross_entropy_with_logits(chosen_out[:, 2], r_ready)
            pos_w = torch.where(d_in > 0.5, 5.0, 1.0)
            loss_din = 0.25 * F.binary_cross_entropy_with_logits(chosen_out[:, 3], d_in, weight=pos_w)

            loss = loss_pi + loss_v + loss_q + loss_rdy + loss_din
            opt.zero_grad()
            loss.backward()
            torch.nn.utils.clip_grad_norm_(net.parameters(), 2.0)
            opt.step()

            tr_loss += float(loss_pi.item()) * len(act)
            tr_acc += int((logits.argmax(dim=1) == act).sum().item())
            tr_cnt += len(act)
        sched.step()

        net.eval()
        val_loss = 0.0
        val_acc = 0
        val_cnt = 0
        with torch.no_grad():
            for st, cf, msk, act, r_net, r_ready, d_in, w in val_loader:
                st = st.to(device, non_blocking=True)
                cf = cf.to(device, non_blocking=True)
                msk = msk.to(device, non_blocking=True)
                act = act.to(device, non_blocking=True)
                out, _ = net(st, cf)
                logits = out[:, :, 0].masked_fill(~msk, -1e9)
                val_loss += float(F.cross_entropy(logits, act, reduction="sum").item())
                val_acc += int((logits.argmax(dim=1) == act).sum().item())
                val_cnt += len(act)
        val_ce = val_loss / val_cnt
        print(
            f"Epoch {ep:02d}/{epochs} | train_ce={tr_loss/tr_cnt:.4f} acc={tr_acc/tr_cnt:.3%} "
            f"| val_ce={val_ce:.4f} val_acc={val_acc/val_cnt:.3%}",
            flush=True,
        )
        if val_ce < best_val:
            best_val = val_ce
            torch.save({"model": net.state_dict(), "val_ce": val_ce, "val_acc": val_acc / val_cnt}, best_pt)
            export_bin(net, best_bin)

    return best_bin


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--godot", required=True, type=Path)
    p.add_argument("--out", required=True, type=Path)
    p.add_argument("--master-v1", required=True, type=Path)
    p.add_argument("--npz", type=Path, required=True)
    p.add_argument("--workers", type=int, default=24)
    p.add_argument("--epochs", type=int, default=15)
    p.add_argument("--eval-walls", type=int, default=100)
    args = p.parse_args()

    out = args.out
    best_bin = train_sl_v2(args.npz, out / "models", epochs=args.epochs)
    print(f"Exported Pro v2 SL weights -> {best_bin} ({best_bin.stat().st_size} B)", flush=True)
    verify_model(best_bin, 2, str(args.godot))

    eval_pool = GodotBatchPool(args.godot, out / "workers_sl_eval", workers=args.workers)
    try:
        ev_v1 = evaluate_vs_opponents(
            eval_pool, best_bin, 9700000, args.eval_walls,
            ["master_v1", "master_v1", "master_v1"], "master_v1",
            extra_models={"master_v1": str(args.master_v1)}, cand_role="pro",
        )
        ev_mixed = evaluate_vs_opponents(
            eval_pool, best_bin, 9700000, args.eval_walls,
            ["medium", "speed", "defense"], "medium", cand_role="pro",
        )
        report = {"sl_v2_bin": str(best_bin), "vs_master_v1": ev_v1, "vs_mixed": ev_mixed}
        (out / "sl_eval.json").write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
        print("Pro v2 SL Eval Summary:", json.dumps(report, ensure_ascii=False, indent=2), flush=True)
    finally:
        eval_pool.close()


if __name__ == "__main__":
    main()
