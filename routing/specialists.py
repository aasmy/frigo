"""Optional English classifiers for choosing bounded help. No response generation."""
from pathlib import Path
import re

import numpy as np


TOPICS = {
    "nutrition": ("state", "batch", "label"),
    "pantry": ("stock", "shopping", "dates"),
    "safety": ("storage", "personal", "allergen"),
}


def fit(features, targets, topic):
    """Fit a separate multinomial classifier, including an out-of-domain class."""
    import torch
    torch.set_num_threads(4)
    names = (*TOPICS[topic], "other")
    x = torch.as_tensor(features, dtype=torch.float64)
    if (x.shape != (len(targets), 384) or not torch.isfinite(x).all()
            or set(targets) != set(names)):
        raise ValueError("Incomplete specialist data")
    y = torch.tensor([names.index(label) for label in targets])
    mean = x.mean(0)
    x = x - mean
    w = torch.zeros((384, len(names)), dtype=x.dtype, requires_grad=True)
    b = torch.zeros(len(names), dtype=x.dtype, requires_grad=True)
    solver = torch.optim.LBFGS([w, b], max_iter=150, line_search_fn="strong_wolfe")

    def objective():
        solver.zero_grad()
        error = torch.nn.functional.cross_entropy(x @ w + b, y, reduction="sum")
        loss = error + 0.01 * w.square().sum()
        loss.backward()
        return loss

    solver.step(objective)
    return dict(labels=names, weights=w.detach().numpy(), bias=(b - mean @ w).detach().numpy())


class Specialist:
    def __init__(self, topic, path):
        self.names = (*TOPICS[topic], "other")
        with np.load(path, allow_pickle=False) as data:
            self.w, self.b = data["weights"], data["bias"]
            if (tuple(data["labels"]) != self.names or self.w.shape != (384, len(self.names))
                    or self.b.shape != (len(self.names),) or not np.isfinite(self.w).all()
                    or not np.isfinite(self.b).all()):
                raise ValueError("Invalid specialist")

    def predict(self, vector):
        scores = vector @ self.w + self.b
        if not np.isfinite(scores).all():
            return None
        best = scores.argmax()
        if best == len(self.names) - 1 or scores[best] - np.sort(scores)[-2] < 1.0:
            return None
        return self.names[best]


class Specialists:
    def __init__(self, directory):
        self.heads = {k: Specialist(k, Path(directory) / (k + ".npz")) for k in TOPICS}

    def choose(self, question, vector, routes):
        # Never divert an existing caution or a photo scan. Only the app can
        # answer a weighed portion or actually change a shopping list.
        if (not re.search("[a-zA-Z]", question) or re.search("[^a-zA-Z0-9\\W]", question)
                or routes & {"health", "vision"}):
            return None
        risk = self.heads["safety"].predict(vector)
        if risk:
            return risk
        if len(routes) != 1:
            return None
        if routes == {"nutrition"}:
            return self.heads["nutrition"].predict(vector)
        if routes == {"pantry"}:
            return self.heads["pantry"].predict(vector)
        if routes == {"other"}:
            found = [self.heads[k].predict(vector) for k in ("nutrition", "pantry")]
            if found.count(None) == 1:
                return found[0] or found[1]
        return None
