"""Verify numerical equivalence between PyTorch MasterNet/MasterNetV2 and GDScript MasterPolicy."""
from pathlib import Path
import argparse
import json
import subprocess
import sys
import tempfile
import torch

from master_net import MasterNet, MasterNetV2, NET_SCALE_POINTS, export_bin, load_bin


def verify_model(model_path: Path | None, version: int, godot: str) -> float:
    game_dir = Path(__file__).resolve().parents[2]
    with tempfile.TemporaryDirectory() as td:
        td_path = Path(td)
        if model_path is None:
            torch.manual_seed(42 + version)
            net = MasterNetV2() if version == 2 else MasterNet()
            bin_path = td_path / f"test_v{version}.bin"
            export_bin(net, bin_path)
        else:
            bin_path = Path(model_path)
        net_reloaded = load_bin(bin_path, "cpu")
        net_reloaded.eval()
        test_script = "res://tests/test_pro_policy.gd" if net_reloaded.version == 2 else "res://tests/test_master_policy.gd"
        dump_path = td_path / "godot_eval.json"

        res = subprocess.run(
            [godot, "--headless", "--path", str(game_dir), "--script", test_script, "--", str(bin_path), str(dump_path)],
            capture_output=True,
            text=True,
            check=False,
        )
        print(res.stdout.strip())
        if res.stderr.strip():
            print("STDERR:", res.stderr.strip())
        assert res.returncode == 0, f"Godot test failed: rc={res.returncode}"

        dump = json.loads(dump_path.read_text(encoding="utf-8"))
        state_t = torch.tensor(dump["state"], dtype=torch.float32).unsqueeze(0)
        cands = dump["candidates"]
        cand_t = torch.tensor([c["features"] for c in cands], dtype=torch.float32).unsqueeze(0)

        with torch.no_grad():
            out, v_norm = net_reloaded(state_t, cand_t)
            out = out[0]
            v_pts = float(v_norm.item()) * NET_SCALE_POINTS
            probs = torch.softmax(out[:, 0], dim=0)
            q_pts = out[:, 1] * NET_SCALE_POINTS
            p_ready = torch.sigmoid(out[:, 2])
            p_dealin = torch.sigmoid(out[:, 3])

        v_diff = abs(v_pts - float(dump["v_points"]))
        max_diff = v_diff
        for i, c in enumerate(cands):
            diffs = [
                abs(float(out[i, 0].item()) - float(c["logit"])),
                abs(float(q_pts[i].item()) - float(c["q_points"])),
                abs(float(p_ready[i].item()) - float(c["p_ready"])),
                abs(float(p_dealin[i].item()) - float(c["p_dealin"])),
                abs(float(probs[i].item()) - float(c["prob"])),
            ]
            max_diff = max(max_diff, max(diffs))
        print(f"EQUIVALENCE_V{net_reloaded.version}_MAX_ABS_DIFF={max_diff:.2e} (v_diff={v_diff:.2e}, num_cands={len(cands)})")
        assert max_diff < 1e-4, f"Equivalence diff too large: {max_diff}"
        return max_diff


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--godot", default=r"C:\Users\xiu\Desktop\Godot_v4.7.2-stable_win64.exe")
    p.add_argument("--version", type=int, choices=[1, 2], default=2)
    p.add_argument("--model", type=Path, default=None)
    args = p.parse_args()
    verify_model(args.model, args.version, args.godot)


if __name__ == "__main__":
    main()
