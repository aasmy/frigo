"""Offline comparison of unconditional and selectively retained history."""
from pathlib import Path

import numpy as np

from routing.dialogue import DIM, PENALTY


class HistoryGate:
    """Decide whether to supply the most recent predicted topic to a head."""

    def __init__(self, weights, bias):
        self.weights = np.asarray(weights, dtype=np.float64)
        self.bias = np.asarray(bias, dtype=np.float64)
        if (self.weights.shape != (DIM,) or self.bias.shape != ()
                or not np.isfinite(self.weights).all() or not np.isfinite(self.bias)):
            raise ValueError("Invalid history parameters")

    def save(self, path):
        with Path(path).open("xb") as stream:
            np.savez(stream, weights=self.weights, bias=self.bias)

    @classmethod
    def load(cls, path):
        with np.load(path, allow_pickle=False) as data:
            return cls(data["weights"], data["bias"])

    def accepts(self, vector):
        x = np.asarray(vector, dtype=np.float64)
        if x.shape != (DIM,) or not np.isfinite(x).all():
            raise ValueError("Expected one finite embedding")
        score = x @ self.weights + self.bias
        if not np.isfinite(score):
            raise ValueError("Invalid history score")
        return bool(score > 0)

    def replay(self, head, vectors, cases):
        if not head.contextual:
            raise ValueError("A contextual head is required")
        outputs = []
        last_case, last_topic = None, None
        for vector, case in zip(vectors, cases, strict=True):
            if not case:
                raise ValueError("Expected a conversation id")
            context = last_topic if case == last_case and self.accepts(vector) else None
            last_topic = head.predict(vector, context)
            outputs.append(last_topic)
            last_case = case
        return outputs


def fit_gate(vectors, continued):
    """Use only turn text for the decision. Keep sentence embeddings frozen."""
    import torch

    x = np.asarray(vectors, dtype=np.float64)
    y = np.asarray(continued)
    if (x.shape != (len(y), DIM) or not np.isfinite(x).all()
            or y.shape != (len(x),) or y.dtype != np.bool_
            or not y.any() or y.all()):
        raise ValueError("Expected aligned embeddings and both continuation classes")

    torch.set_num_threads(4)
    x = torch.as_tensor(x)
    mean = x.mean(0)
    x = x - mean
    y = torch.as_tensor(y, dtype=x.dtype)
    n = len(y)
    scale = torch.where(y.bool(), n / (2 * y.sum()), n / (2 * (n - y.sum())))
    w = torch.zeros(DIM, dtype=x.dtype, requires_grad=True)
    b = torch.zeros((), dtype=x.dtype, requires_grad=True)
    solver = torch.optim.LBFGS([w, b], max_iter=150, line_search_fn="strong_wolfe")

    def objective():
        solver.zero_grad()
        error = torch.nn.functional.binary_cross_entropy_with_logits(
            x @ w + b, y, weight=scale, reduction="sum")
        loss = error + PENALTY * w.square().sum()
        loss.backward()
        return loss

    solver.step(objective)
    return HistoryGate(w.detach().numpy(), (b - mean @ w).detach().numpy())
