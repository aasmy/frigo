"""Offline English topic comparison. Predictions are never used to write replies."""
from pathlib import Path

import numpy as np


LABELS = ("meal", "nutrition", "stock", "shopping", "dates", "storage",
          "allergen", "health", "other")
DIM = 384
STATE_SCALE = 0.18
PENALTY = 0.04


def features(vectors, previous, contextual):
    x = np.asarray(vectors, dtype=np.float64)
    if x.shape != (len(previous), DIM) or not np.isfinite(x).all():
        raise ValueError("Expected one finite embedding per turn")
    if not contextual:
        return x
    history = np.zeros((len(x), len(LABELS)))
    for index, tag in enumerate(previous):
        if tag is not None:
            history[index, LABELS.index(tag)] = STATE_SCALE
    return np.concatenate((x, history), axis=1)


class TopicHead:
    def __init__(self, weights, bias):
        self.weights = np.asarray(weights, dtype=np.float64)
        self.bias = np.asarray(bias, dtype=np.float64)
        n = len(LABELS)
        if (self.weights.shape not in ((DIM, n), (DIM + n, n))
                or self.bias.shape != (n,) or not np.isfinite(self.weights).all()
                or not np.isfinite(self.bias).all()):
            raise ValueError("Invalid topic parameters")
        self.contextual = self.weights.shape[0] != DIM

    def save(self, path):
        with Path(path).open("xb") as stream:
            np.savez(stream, labels=LABELS, scale=STATE_SCALE,
                     weights=self.weights, bias=self.bias)

    @classmethod
    def load(cls, path):
        with np.load(path, allow_pickle=False) as data:
            if tuple(data["labels"]) != LABELS or data["scale"].item() != STATE_SCALE:
                raise ValueError("Incompatible topic parameters")
            return cls(data["weights"], data["bias"])

    def predict(self, vector, previous=None):
        x = features([vector], [previous], self.contextual)[0]
        logits = x @ self.weights + self.bias
        if not np.isfinite(logits).all():
            raise ValueError("Invalid topic score")
        return LABELS[int(logits.argmax())]

    def replay(self, vectors, cases):
        """Use predicted history only. Reset on every conversation boundary."""
        outputs = []
        last_case, last_label = None, None
        for vector, case in zip(vectors, cases, strict=True):
            if not case:
                raise ValueError("A conversation id is required")
            if case != last_case:
                last_case, last_label = case, None
            last_label = self.predict(vector, last_label)
            outputs.append(last_label)
        return outputs


def fit(vectors, previous, labels, *, contextual):
    """Fit a balanced multinomial head, keeping every supplied vector frozen."""
    import torch

    if len(previous) != len(labels) or set(labels) != set(LABELS):
        raise ValueError("Missing or incompatible topic labels")
    torch.set_num_threads(4)
    x = torch.as_tensor(features(vectors, previous, contextual))
    y = torch.tensor([LABELS.index(label) for label in labels])
    scale = len(y) / (len(LABELS) * torch.bincount(y).to(x.dtype))
    mean = x.mean(0)
    x = x - mean
    w = torch.zeros((x.shape[1], len(LABELS)), dtype=x.dtype, requires_grad=True)
    b = torch.zeros(len(LABELS), dtype=x.dtype, requires_grad=True)
    solver = torch.optim.LBFGS([w, b], max_iter=150, line_search_fn="strong_wolfe")

    def objective():
        solver.zero_grad()
        error = torch.nn.functional.cross_entropy(
            x @ w + b, y, weight=scale, reduction="sum")
        loss = error + PENALTY * w.square().sum()
        loss.backward()
        return loss

    solver.step(objective)
    return TopicHead(w.detach().numpy(), (b - mean @ w).detach().numpy())
