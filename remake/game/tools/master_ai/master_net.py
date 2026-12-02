"""Shared-action policy + multi-head value network matching MasterPolicy.gd."""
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
NET_SCALE_POINTS = 20.0


class MasterNet(nn.Module):
    def __init__(
        self,
        state_dim: int = STATE_DIM,
        action_dim: int = ACTION_DIM,
        hidden_dim: int = HIDDEN_DIM,
        proj_dim: int = PROJ_DIM,
        head_dim: int = HEAD_DIM,
    ) -> None:
        super().__init__()
        self.state_dim = state_dim
        self.action_dim = action_dim
        self.hidden_dim = hidden_dim
        self.proj_dim = proj_dim
        self.head_dim = head_dim

        self.fc_in = nn.Linear(state_dim, hidden_dim)
        self.fc_res = nn.Linear(hidden_dim, hidden_dim)
        self.fc_v = nn.Linear(hidden_dim, 1)
        self.fc_g = nn.Linear(hidden_dim, proj_dim, bias=False)
        self.fc_a = nn.Linear(action_dim, proj_dim, bias=True)
        self.fc_2 = nn.Linear(proj_dim, head_dim)
        self.fc_out = nn.Linear(head_dim, 4)

    def encode_state(self, state: torch.Tensor):
        h0 = F.silu(self.fc_in(state))
        h_state = h0 + F.silu(self.fc_res(h0))
        v_norm = self.fc_v(h_state).squeeze(-1)
        g_proj = self.fc_g(h_state)
        return g_proj, v_norm

    def score_candidates(self, g_proj: torch.Tensor, cand_features: torch.Tensor) -> torch.Tensor:
        # g_proj: (..., proj_dim) or (B, 1, proj_dim), cand_features: (B, K, action_dim)
        if g_proj.dim() == cand_features.dim() - 1:
            g_proj = g_proj.unsqueeze(-2)
        u = F.silu(g_proj + self.fc_a(cand_features))
        h2 = F.silu(self.fc_2(u))
        return self.fc_out(h2)  # (..., K, 4): [logit, q_norm, logit_ready, logit_dealin]

    def forward(self, state: torch.Tensor, cand_features: torch.Tensor):
        g_proj, v_norm = self.encode_state(state)
        out = self.score_candidates(g_proj, cand_features)
        return out, v_norm


def export_bin(model: MasterNet, path: Path) -> None:
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    header = struct.pack(
        "<4s6I",
        MAGIC,
        VERSION,
        model.state_dim,
        model.action_dim,
        model.hidden_dim,
        model.proj_dim,
        model.head_dim,
    )
    tensors = [
        model.fc_in.weight,
        model.fc_in.bias,
        model.fc_res.weight,
        model.fc_res.bias,
        model.fc_v.weight,
        model.fc_v.bias,
        model.fc_g.weight,
        model.fc_a.weight,
        model.fc_a.bias,
        model.fc_2.weight,
        model.fc_2.bias,
        model.fc_out.weight,
        model.fc_out.bias,
    ]
    buf = bytearray(header)
    for t in tensors:
        arr = np.ascontiguousarray(t.detach().cpu().to(torch.float32).numpy().ravel(), dtype="<f4")
        buf.extend(arr.tobytes())
    tmp = path.with_suffix(".bin.tmp")
    tmp.write_bytes(bytes(buf))
    tmp.replace(path)


def load_bin(path: Path, device: str = "cpu") -> MasterNet:
    raw = Path(path).read_bytes()
    magic, ver, g, a, h, u, d = struct.unpack_from("<4s6I", raw, 0)
    assert magic == MAGIC and ver == VERSION, (magic, ver)
    model = MasterNet(g, a, h, u, d)
    floats = np.frombuffer(raw[28:], dtype="<f4")
    tensors = [
        model.fc_in.weight,
        model.fc_in.bias,
        model.fc_res.weight,
        model.fc_res.bias,
        model.fc_v.weight,
        model.fc_v.bias,
        model.fc_g.weight,
        model.fc_a.weight,
        model.fc_a.bias,
        model.fc_2.weight,
        model.fc_2.bias,
        model.fc_out.weight,
        model.fc_out.bias,
    ]
    off = 0
    with torch.no_grad():
        for t in tensors:
            n = t.numel()
            t.copy_(torch.from_numpy(floats[off : off + n].copy()).view_as(t))
            off += n
    assert off == len(floats)
    return model.to(device)
