"""Bilingual decoder with tied embeddings and causal self-attention."""
from dataclasses import dataclass

import torch
from torch import nn
from torch.nn import functional as F


@dataclass(frozen=True)
class Shape:
    vocab: int = 24576
    width: int = 768
    layers: int = 12
    heads: int = 12
    hidden: int = 2048
    context: int = 512


class Layer(nn.Module):
    def __init__(self, cfg):
        super().__init__()
        self.heads = cfg.heads
        w = cfg.width
        self.norm1 = nn.LayerNorm(w)
        self.qkv = nn.Linear(w, w * 3, bias=False)
        self.out = nn.Linear(w, w, bias=False)
        self.norm2 = nn.LayerNorm(w)
        self.up = nn.Linear(w, 2 * cfg.hidden, bias=False)
        self.down = nn.Linear(cfg.hidden, w, bias=False)

    def forward(self, inputs):
        b, t, w = inputs.shape
        split = self.qkv(self.norm1(inputs)).view(b, t, 3, self.heads, w // self.heads)
        q, k, v = split.permute(2, 0, 3, 1, 4).unbind()
        attended = F.scaled_dot_product_attention(q, k, v, is_causal=True)
        x = inputs + self.out(attended.transpose(1, 2).reshape(b, t, w))
        a, b = self.up(self.norm2(x)).chunk(2, dim=-1)
        return x + self.down(F.silu(a) * b)


class LanguageModel(nn.Module):
    def __init__(self, cfg):
        super().__init__()
        self.cfg = cfg
        self.tokens = nn.Embedding(cfg.vocab, cfg.width)
        self.pos = nn.Embedding(cfg.context, cfg.width)
        self.layers = nn.ModuleList(Layer(cfg) for _ in range(cfg.layers))
        self.norm = nn.LayerNorm(cfg.width)
        for m in self.modules():
            if isinstance(m, (nn.Embedding, nn.Linear)):
                nn.init.normal_(m.weight, std=0.02)
        for layer in self.layers:
            for branch in (layer.out, layer.down):
                nn.init.normal_(branch.weight, std=0.02 / (2 * cfg.layers) ** 0.5)

    def forward(self, ids, last=False):
        x = self.tokens(ids) + self.pos(torch.arange(ids.shape[1], device=ids.device))
        for layer in self.layers:
            x = layer(x)
        if last:
            x = x[:, -1:]
        return F.linear(self.norm(x), self.tokens.weight)
