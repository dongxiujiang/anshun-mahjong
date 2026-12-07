"""Shared-action policy and multi-head value networks matching MasterPolicy.gd."""
from pathlib import Path
import struct
import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

MAGIC = b"DXMA"
VERSION = 1
STATE_DIM = 148
ACTION_DIM = 24
HIDDEN_DIM = 128
PROJ_DIM = 64
HEAD_DIM = 32

VERSION_V2 = 2
STATE_DIM_V2 = 230
ACTION_DIM_V2 = 36
HIDDEN_DIM_V2 = 192
PROJ_DIM_V2 = 96
HEAD_DIM_V2 = 48
VERSION_V3 = 3
ACTION_DIM_V3 = 44

NET_SCALE_POINTS = 20.0


class MasterNet(nn.Module):
    def __init__(
        self,
        state_dim: int = STATE_DIM,
        action_dim: int = ACTION_DIM,
        hidden_dim: int = HIDDEN_DIM,
        proj_dim: int = PROJ_DIM,
        head_dim: int = HEAD_DIM,
        version: int = VERSION,
    ) -> None:
        super().__init__()
        self.version = version
        self.state_dim = state_dim
        self.action_dim = action_dim
        self.hidden_dim = hidden_dim
        self.proj_dim = proj_dim
        self.head_dim = head_dim

        self.fc_in = nn.Linear(state_dim, hidden_dim)
        self.fc_res = nn.Linear(hidden_dim, hidden_dim)
        self.fc_res2 = nn.Linear(hidden_dim, hidden_dim) if version in (2, 3) else None
        self.fc_v = nn.Linear(hidden_dim, 1)
        self.fc_g = nn.Linear(hidden_dim, proj_dim, bias=False)
        self.fc_a = nn.Linear(action_dim, proj_dim, bias=True)
        self.fc_2 = nn.Linear(proj_dim, head_dim)
        self.fc_out = nn.Linear(head_dim, 4)

    def encode_state(self, state: torch.Tensor):
        h0 = F.silu(self.fc_in(state))
        h_state = h0 + F.silu(self.fc_res(h0))
        if self.fc_res2 is not None:
            h_state = h_state + F.silu(self.fc_res2(h_state))
        v_norm = self.fc_v(h_state).squeeze(-1)
        g_proj = self.fc_g(h_state)
        return g_proj, v_norm

    def score_candidates(self, g_proj: torch.Tensor, cand_features: torch.Tensor) -> torch.Tensor:
        if g_proj.dim() == cand_features.dim() - 1:
            g_proj = g_proj.unsqueeze(-2)
        if self.version == VERSION_V3:
            # Keep the v2 matmul width and accumulation when the extension is zero.
            old = cand_features[..., :ACTION_DIM_V2].contiguous()
            extra = cand_features[..., ACTION_DIM_V2:].contiguous()
            weights = self.fc_a.weight
            action_proj = F.linear(old, weights[:, :ACTION_DIM_V2].contiguous(), self.fc_a.bias)
            action_proj = action_proj + F.linear(extra, weights[:, ACTION_DIM_V2:].contiguous())
        else:
            action_proj = self.fc_a(cand_features)
        u = F.silu(g_proj + action_proj)
        h2 = F.silu(self.fc_2(u))
        return self.fc_out(h2)

    def forward(self, state: torch.Tensor, cand_features: torch.Tensor):
        g_proj, v_norm = self.encode_state(state)
        out = self.score_candidates(g_proj, cand_features)
        return out, v_norm


def MasterNetV2(
    state_dim: int = STATE_DIM_V2,
    action_dim: int = ACTION_DIM_V2,
    hidden_dim: int = HIDDEN_DIM_V2,
    proj_dim: int = PROJ_DIM_V2,
    head_dim: int = HEAD_DIM_V2,
) -> MasterNet:
    return MasterNet(state_dim, action_dim, hidden_dim, proj_dim, head_dim, version=VERSION_V2)


def MasterNetV3() -> MasterNet:
    return MasterNet(STATE_DIM_V2, ACTION_DIM_V3, HIDDEN_DIM_V2, PROJ_DIM_V2, HEAD_DIM_V2, version=VERSION_V3)


def expand_v2_to_v3(source: Path, target: Path) -> None:
    old = load_bin(source)
    assert (old.version, old.state_dim, old.action_dim, old.hidden_dim, old.proj_dim, old.head_dim) == (2, 230, 36, 192, 96, 48)
    expanded = MasterNetV3()
    with torch.no_grad():
        for name, dest in expanded.named_parameters():
            src = old.get_parameter(name)
            if name == "fc_a.weight":
                dest.zero_()
                dest[:, :ACTION_DIM_V2].copy_(src)
            else:
                dest.copy_(src)
    export_bin(expanded, target)
    reloaded = load_bin(target)
    for name, param in reloaded.named_parameters():
        src = old.get_parameter(name).detach().numpy()
        dest = param.detach().numpy()
        if name == "fc_a.weight":
            assert dest[:, ACTION_DIM_V2:].tobytes() == bytes(4 * PROJ_DIM_V2 * (ACTION_DIM_V3 - ACTION_DIM_V2))
            dest = dest[:, :ACTION_DIM_V2]
        assert src.tobytes() == dest.tobytes(), name
    assert target.stat().st_size - source.stat().st_size == 4 * PROJ_DIM_V2 * (ACTION_DIM_V3 - ACTION_DIM_V2)


def _tensor_order(model: MasterNet) -> list[torch.Tensor]:
    tensors = [
        model.fc_in.weight,
        model.fc_in.bias,
        model.fc_res.weight,
        model.fc_res.bias,
    ]
    if model.fc_res2 is not None:
        tensors.extend([model.fc_res2.weight, model.fc_res2.bias])
    tensors.extend([
        model.fc_v.weight,
        model.fc_v.bias,
        model.fc_g.weight,
        model.fc_a.weight,
        model.fc_a.bias,
        model.fc_2.weight,
        model.fc_2.bias,
        model.fc_out.weight,
        model.fc_out.bias,
    ])
    return tensors


def export_bin(model: MasterNet, path: Path) -> None:
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    header = struct.pack(
        "<4s6I",
        MAGIC,
        int(getattr(model, "version", 2 if model.fc_res2 is not None else 1)),
        model.state_dim,
        model.action_dim,
        model.hidden_dim,
        model.proj_dim,
        model.head_dim,
    )
    buf = bytearray(header)
    for t in _tensor_order(model):
        arr = np.ascontiguousarray(t.detach().cpu().to(torch.float32).numpy().ravel(), dtype="<f4")
        buf.extend(arr.tobytes())
    tmp = path.with_suffix(".bin.tmp")
    tmp.write_bytes(bytes(buf))
    tmp.replace(path)


def load_bin(path: Path, device: str = "cpu") -> MasterNet:
    raw = Path(path).read_bytes()
    magic, ver, g, a, h, u, d = struct.unpack_from("<4s6I", raw, 0)
    assert magic == MAGIC and ver in (1, 2, 3), (magic, ver)
    if ver == VERSION_V3:
        assert (g, a, h, u, d) == (STATE_DIM_V2, ACTION_DIM_V3, HIDDEN_DIM_V2, PROJ_DIM_V2, HEAD_DIM_V2), (g, a, h, u, d)
    model = MasterNet(g, a, h, u, d, version=ver)
    floats = np.frombuffer(raw[28:], dtype="<f4")
    off = 0
    with torch.no_grad():
        for t in _tensor_order(model):
            n = t.numel()
            t.copy_(torch.from_numpy(floats[off : off + n].copy()).view_as(t))
            off += n
    assert off == len(floats), (off, len(floats))
    return model.to(device)
