"""Evaluate shortcut suggestions on an unanswered English question, offline."""
from pathlib import Path

import numpy as np

from routing.dialogue import DIM, LABELS, features


DESTINATIONS = ("meal", "nutrition", "stock", "shopping", "dates")
OUTPUTS = (*DESTINATIONS, "reject")


def target(label):
    if label not in LABELS:
        raise ValueError("Unrecognized topic")
    return label if label in DESTINATIONS else "reject"


def _validated(scores, reference):
    own = np.asarray(scores, dtype=np.float64)
    other = np.asarray(reference, dtype=np.float64)
    for values, names in ((own, OUTPUTS), (other, LABELS)):
        if (values.shape != (len(names),) or not np.isfinite(values).all()
                or (values < 0).any() or (values > 1).any()):
            raise ValueError("Invalid probability vector")
    if not np.isclose(other.sum(), 1):
        raise ValueError("Expected a distribution over topics")
    return own, other


def choice(scores, reference, *, unanswered):
    """Abstain unless two classifiers agree. Never replace an existing reply."""
    if unanswered is not True:
        return None
    own, other = _validated(scores, reference)
    best = own.argmax()
    name = OUTPUTS[best]
    if (name == "reject" or own[best] < 0.8 or np.delete(own, best).max() > 0.1
            or other[LABELS.index(name)] < 0.7):
        return None
    return name


def majority_choice(scores, reference, *, unanswered):
    """Offline coverage comparison with the same rejection categories."""
    if unanswered is not True:
        return None
    own, other = _validated(scores, reference)
    name = OUTPUTS[own.argmax()]
    if (name == "reject" or own[OUTPUTS.index("reject")] > 0.2
            or other[LABELS.index(name)] <= 0.5
            or np.count_nonzero(own == own.max()) != 1):
        return None
    return name


class Recovery:
    def __init__(self, weights, bias):
        self.weights = np.asarray(weights, dtype=np.float64)
        self.bias = np.asarray(bias, dtype=np.float64)
        if (self.weights.shape != (DIM, len(OUTPUTS))
                or self.bias.shape != (len(OUTPUTS),)
                or not np.isfinite(self.weights).all()
                or not np.isfinite(self.bias).all()):
            raise ValueError("Incompatible shortcut weights")

    def save(self, path):
        with Path(path).open("xb") as stream:
            np.savez(stream, weights=self.weights, bias=self.bias, labels=OUTPUTS)

    @classmethod
    def load(cls, path):
        with np.load(path, allow_pickle=False) as data:
            if tuple(data["labels"]) != OUTPUTS:
                raise ValueError("Wrong destination order")
            return cls(data["weights"], data["bias"])

    def scores(self, vectors):
        matrix = features(vectors, [None] * len(vectors), False)
        logits = matrix @ self.weights + self.bias
        if not np.isfinite(logits).all():
            raise ValueError("Invalid shortcut score")
        return np.exp(-np.logaddexp(0, -logits))


def fit(vectors, labels):
    """One independent binary decision per destination and a rejection veto."""
    import torch

    groups = [target(label) for label in labels]
    if set(groups) != set(OUTPUTS):
        raise ValueError("Every destination needs positive and negative examples")
    matrix = features(vectors, [None] * len(groups), False)
    torch.set_num_threads(4)
    x = torch.as_tensor(matrix)
    y = torch.tensor([[label == dest for dest in OUTPUTS] for label in groups],
                     dtype=x.dtype)
    w = torch.zeros((DIM, len(OUTPUTS)), dtype=x.dtype, requires_grad=True)
    b = torch.zeros(len(OUTPUTS), dtype=x.dtype, requires_grad=True)
    optimizer = torch.optim.LBFGS([w, b], max_iter=150, line_search_fn="strong_wolfe")

    def loss():
        optimizer.zero_grad()
        error = torch.nn.functional.binary_cross_entropy_with_logits(
            x @ w + b, y, reduction="sum")
        value = error + 0.04 * w.square().sum()
        value.backward()
        return value

    optimizer.step(loss)
    return Recovery(w.detach().numpy(), b.detach().numpy())
