"""Offline detection of cooking instructions for a named dish."""

from pathlib import Path

import numpy as np

from routing.dialogue import DIM, fit_balanced
from routing.method_intent import LABELS as TASKS
from routing.method_scores import _scores, _vectors
from routing.recipe_phrases import Phrases


LABELS = TASKS + ("outside",)
_METHOD = LABELS.index("method")


def support(menu, training):
    """Learn context words from matched requests, never ingredient fragments."""
    vocabulary = set()
    for row in training:
        if row["label"] != "method":
            continue
        tokens = row["tokens"]
        if tokens.count("@dish") != 1:
            raise ValueError("Expected one masked dish")
        vocabulary.update(word for word in tokens if word.isalpha())
    if not vocabulary:
        raise ValueError("Missing method examples")
    return Phrases(menu, vocabulary)


class RecipeDetector:
    """A high score is only one condition for offering a recipe."""

    def __init__(self, weights, bias, threshold):
        self.weights = np.asarray(weights, dtype=np.float64)
        self.bias = np.asarray(bias, dtype=np.float64)
        self.threshold = float(threshold)
        if (self.weights.shape != (DIM, len(LABELS))
                or self.bias.shape != (len(LABELS),)
                or not np.isfinite(self.weights).all()
                or not np.isfinite(self.bias).all()
                or not 0.5 <= self.threshold <= 1.0):
            raise ValueError("Invalid detector parameters")

    @classmethod
    def fit(cls, vectors, labels, folds):
        x = _vectors(vectors)
        folds = np.asarray(folds)
        if (len(labels) != len(x) or set(labels) != set(LABELS)
                or folds.shape != (len(x),) or folds.dtype.kind not in "iu"
                or len(set(folds)) < 2):
            raise ValueError("Expected a fold and class for every vector")
        held = np.empty((len(x), len(LABELS)))
        for fold in np.unique(folds):
            test = folds == fold
            train = [v for i, v in enumerate(labels) if not test[i]]
            held[test] = _scores(x[test], *fit_balanced(x[~test], train, LABELS))
        negative = np.asarray(labels) != "method"
        threshold = max(0.5, held[negative, _METHOD].max())
        return cls(*fit_balanced(x, labels, LABELS), threshold), held

    def predict(self, vectors):
        scores = _scores(_vectors(vectors), self.weights, self.bias)
        return scores[:, _METHOD] > self.threshold, scores

    def save(self, path):
        with Path(path).open("xb") as stream:
            np.savez(stream, labels=LABELS, weights=self.weights, bias=self.bias,
                     threshold=self.threshold)

    @classmethod
    def load(cls, path):
        with np.load(path, allow_pickle=False) as data:
            if (tuple(data["labels"]) != LABELS
                    or data["threshold"].shape != ()):
                raise ValueError("Incompatible method detector")
            return cls(data["weights"], data["bias"], data["threshold"].item())
