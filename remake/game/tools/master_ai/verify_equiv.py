"""Verify numerical equivalence between PyTorch MasterNet and GDScript MasterPolicy."""
from pathlib import Path
import json
import subprocess
import sys
import tempfile
import torch

from master_net import MasterNet, NET_SCALE_POINTS, export_bin, load_bin


def main() -> None:
    godot = sys.argv[1] if len(sys.argv) > 1 else r"C:\Users\xiu\Desktop\Godot_v4.7.2-stable_win64.exe"
    game_dir = Path(__file__).resolve().parents[2]
    torch.manual_seed(42)
    net = MasterNet()
    with tempfile.TemporaryDirectory() as td:
        td_path = Path(td)
        bin_path = td_path / "test_model.bin"
        dump_path = td_path / "godot_eval.json"
        export_bin(net, bin_path)
        net_reloaded = load_bin(bin_path, "cpu")
        net_reloaded.eval()

        res = subprocess.run(
            [
                godot,
                "--headless",
                "--path",
                str(game_dir),
                "--script",
                "res://tests/test_master_policy.gd",
                "--",
                str(bin_path),
                str(dump_path),
            ],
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
        print(f"EQUIVALENCE_MAX_ABS_DIFF={max_diff:.2e} (v_diff={v_diff:.2e}, num_cands={len(cands)})")
        assert max_diff < 1e-4, f"Equivalence diff too large: {max_diff}"


if __name__ == "__main__":
    main()
