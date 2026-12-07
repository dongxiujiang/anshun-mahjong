"""Verify numerical equivalence between PyTorch and GDScript DXMA policies."""
from pathlib import Path
import argparse
import json
import subprocess
import tempfile
import torch

from master_net import MasterNet, MasterNetV2, MasterNetV3, NET_SCALE_POINTS, export_bin, load_bin


def godot_dump(godot, project, script, *paths):
    res = subprocess.run(
        [godot, "--headless", "--path", str(project), "--script", script, "--", *map(str, paths)],
        capture_output=True, encoding="utf-8", errors="replace", timeout=120,
    )
    print(res.stdout.strip(), flush=True)
    errors = [line for line in res.stderr.splitlines() if "ERROR:" in line
              and line != "ERROR: Failed to read the root certificate store."]
    assert res.returncode == 0 and not errors, f"Godot test failed: rc={res.returncode}\n{res.stderr}"


@torch.no_grad()
def outputs(net, dump):
    state = torch.tensor(dump["state"], dtype=torch.float32).unsqueeze(0)
    features = torch.tensor([c["features"] for c in dump["candidates"]], dtype=torch.float32).unsqueeze(0)
    out, value = net(state, features)
    logits, q, ready, dealin = out[0].double().T
    return {"logit": logits, "q_points": q * NET_SCALE_POINTS, "p_ready": ready.sigmoid(),
            "p_dealin": dealin.sigmoid(), "prob": logits.softmax(0), "v_points": value.double() * NET_SCALE_POINTS}


def godot_outputs(dump):
    columns = ("logit", "q_points", "p_ready", "p_dealin", "prob")
    return {**{k: torch.tensor([c[k] for c in dump["candidates"]], dtype=torch.float64) for k in columns},
            "v_points": torch.tensor([dump["v_points"]], dtype=torch.float64)}


def verify_model(model_path: Path | None, version: int, godot: str, project: Path | None = None) -> float:
    game_dir = project or Path(__file__).resolve().parents[2]
    with tempfile.TemporaryDirectory() as td:
        td_path = Path(td)
        if model_path is None:
            torch.manual_seed(42 + version)
            net = {1: MasterNet, 2: MasterNetV2, 3: MasterNetV3}[version]()
            bin_path = td_path / f"test_v{version}.bin"
            export_bin(net, bin_path)
        else:
            bin_path = Path(model_path)
        net_reloaded = load_bin(bin_path, "cpu")
        net_reloaded.eval()
        test_script = "res://tests/test_pro_policy.gd" if net_reloaded.version in (2, 3) else "res://tests/test_master_policy.gd"
        dump_path = td_path / "godot_eval.json"
        godot_dump(godot, game_dir, test_script, bin_path, dump_path)
        dump = json.loads(dump_path.read_text(encoding="utf-8"))
        pt, gd = outputs(net_reloaded, dump), godot_outputs(dump)
        errors = {k: float((pt[k] - gd[k]).abs().max()) for k in pt}
        max_diff = max(errors.values())
        print(f"EQUIVALENCE_V{net_reloaded.version}_MAX_ABS_DIFF={max_diff:.2e} {errors}", flush=True)
        assert max_diff < 1e-4, f"Equivalence diff too large: {max_diff}"
        return max_diff


def verify_zero_init(source: Path, expanded: Path, godot: str, project: Path, evidence: Path) -> dict:
    godot_dump(godot, project, "res://tests/test_pro_policy.gd", expanded, evidence, source)
    positions = json.loads(evidence.read_text(encoding="utf-8"))
    assert len(positions) == 50 and len({p["seed"] for p in positions}) == 50
    net2, net3 = load_bin(source).eval(), load_bin(expanded).eval()
    fields = ("logit", "q_points", "p_ready", "p_dealin", "prob", "v_points")
    pairs = (("pytorch_v2_vs_v3", 0, 1), ("godot_v2_vs_v3", 2, 3),
             ("cross_v2", 0, 2), ("cross_v3", 1, 3))
    errors = {label: dict.fromkeys(fields, 0.0) for label, _, _ in pairs}
    for p in positions:
        v2, v3 = p["v2"], p["v3"]
        results = [outputs(net2, v2), outputs(net3, v3), godot_outputs(v2), godot_outputs(v3)]
        for label, a, b in pairs:
            for key in fields:
                diff = float((results[a][key] - results[b][key]).abs().max())
                assert torch.isfinite(torch.tensor(diff)), (key, p["seed"])
                errors[label][key] = max(errors[label][key], diff)
    print("50-position zero-init equivalence:", errors, flush=True)
    for label in ("pytorch_v2_vs_v3", "godot_v2_vs_v3"):
        assert max(errors[label].values()) < 1e-6, errors
    for label in ("cross_v2", "cross_v3"):
        assert max(errors[label].values()) < 1e-4, errors
    return {"positions": len(positions), "candidates": sum(len(p["v2"]["candidates"]) for p in positions),
            "phases": sorted({p["phase"] for p in positions}), "max_abs": errors}


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--godot", default=r"C:\Users\xiu\Desktop\Godot_v4.7.2-stable_win64.exe")
    p.add_argument("--version", type=int, choices=[1, 2, 3], default=2)
    p.add_argument("--model", type=Path, default=None)
    args = p.parse_args()
    verify_model(args.model, args.version, args.godot)


if __name__ == "__main__":
    main()
