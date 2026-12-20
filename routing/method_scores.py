"""Offline intent classifier with class cutoffs learned from held-out frames."""
from pathlib import Path

import numpy as np

from routing.dialogue import DIM, fit_balanced
from routing.method_intent import LABELS


def phrasing(tokens):
    if tokens.count("@dish") != 1:
        raise ValueError("Expected a single title")
    slots = {"@dish": "this dish", "@product": "this ingredient"}
    return " ".join(slots.get(token, token) for token in tokens)


def _vectors(x):
    x = np.asarray(x, dtype=np.float64)
    if (x.ndim != 2 or not len(x) or x.shape[1] != DIM
            or not np.isfinite(x).all()
            or not np.allclose(np.linalg.norm(x, axis=1), 1.0, atol=1e-5)):
        raise ValueError("Expected normalized sentence vectors")
    return x


def _scores(x, w, b):
    logits = x @ w + b
    if not np.isfinite(logits).all():
        raise ValueError("Invalid logits")
    probs = np.exp(logits - logits.max(axis=1, keepdims=True))
    return probs / probs.sum(axis=1, keepdims=True)


def thresholds(scores, labels):
    """Exclude ties with the highest mistaken score for each predicted class."""
    scores = np.asarray(scores, dtype=np.float64)
    if (scores.shape != (len(labels), len(LABELS)) or set(labels) != set(LABELS)
            or not np.isfinite(scores).all() or np.any(scores < 0)
            or np.any(scores > 1) or not np.allclose(scores.sum(axis=1), 1.0)):
        raise ValueError("Expected one distribution per labeled example")
    result = np.full(len(LABELS), 0.5)
    for prob, label in zip(scores, labels):
        best = int(prob.argmax())
        if LABELS[best] != label:
            result[best] = max(result[best], prob[best])
    return result


class MethodScores:
    def __init__(self, weights, bias, cutoffs):
        self.weights = np.asarray(weights, dtype=np.float64)
        self.bias = np.asarray(bias, dtype=np.float64)
        self.cutoffs = np.asarray(cutoffs, dtype=np.float64)
        n = len(LABELS)
        if (self.weights.shape != (DIM, n) or self.bias.shape != (n,)
                or self.cutoffs.shape != (n,) or np.any(self.cutoffs < 0.5)
                or np.any(self.cutoffs > 1)
                or not all(np.isfinite(x).all() for x in (self.weights, self.bias, self.cutoffs))):
            raise ValueError("Invalid classifier parameters")

    @classmethod
    def fit(cls, vectors, labels, groups):
        """All variants sharing a frame must be assigned the same group."""
        x = _vectors(vectors)
        groups = np.asarray(groups)
        if (len(labels) != len(x) or set(labels) != set(LABELS)
                or groups.shape != (len(x),) or groups.dtype.kind not in "iu"
                or len(set(groups)) < 2):
            raise ValueError("Inconsistent folds or labels")
        held = np.zeros((len(x), len(LABELS)))
        for group in np.unique(groups):
            test = groups == group
            train_labels = [label for i, label in enumerate(labels) if not test[i]]
            w, b = fit_balanced(x[~test], train_labels, LABELS)
            held[test] = _scores(x[test], w, b)
        cutoffs = thresholds(held, labels)
        return cls(*fit_balanced(x, labels, LABELS), cutoffs), held

    def predict(self, vectors):
        scores = _scores(_vectors(vectors), self.weights, self.bias)
        labels = [LABELS[i] if p[i] > self.cutoffs[i] else None
                  for p, i in zip(scores, scores.argmax(axis=1))]
        return labels, scores

    def save(self, path):
        with Path(path).open("xb") as stream:
            np.savez(stream, labels=LABELS, weights=self.weights, bias=self.bias,
                     cutoffs=self.cutoffs)

    @classmethod
    def load(cls, path):
        with np.load(path, allow_pickle=False) as data:
            if tuple(data["labels"]) != LABELS:
                raise ValueError("Incompatible labels")
            return cls(data["weights"], data["bias"], data["cutoffs"])
