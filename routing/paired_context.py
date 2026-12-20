"""Offline contrastive ranking of masked single-food questions."""
from pathlib import Path
import re

import numpy as np

from routing.dialogue import DIM, PENALTY
from routing.ingredient import CLASSES

# A word outside this set prevents suggesting a reference, even when the
# classifier is confident. This filter never decides the nutrient or weight.
_ALLOWED = frozenset("""
a an the my our some this that its for in from of on at to by before up per
and with please can could would should how what much many is are was were
do does did will you i we it me us myself there about them their they these
those have has had get give got find show check look see tell read know give
calculate count amount total work out figure contain contains provide want need
like love curious help information content facts breakdown value values numbers
nutrients nutrient nutritional nutrition calories calorie energy fat protein
carb carbs carbohydrate carbohydrates fiber fibre sodium macros raw fresh
edible only alone serving portion helping bowl small medium large slice handful
food ingredient grams gram g weight weighs weigh weighing weighed scale just
set aside ate eaten eating thinking already still now yet today tonight breakfast
lunch dinner meal frigo thanks thank hi hello morning afternoon exactly
""".split())
_MEASURE = re.compile(r"\b[1-9]\d{0,3}\s*(?:grams?|g)\b", re.ASCII)
_UNCERTAIN = re.compile(r"\b(?:about|around|or|up to|at (?:least|most))\s+[0-9]")
_CONTRACTION = re.compile(r"\b(i'm|i've|i'd|we'd|what's|it's|that's|haven't)\b")
_EXPAND = {
    "i'm": "i", "i've": "i have", "i'd": "i would", "we'd": "we would",
    "what's": "what is", "it's": "it is", "that's": "that is",
    "haven't": "have not",
}


def veto(lexicon, question):
    span = lexicon.find(question)
    if span is None:
        return True
    text = span.mask(question).lower().replace("’", "'")
    text = _CONTRACTION.sub(lambda m: _EXPAND[m[1]], text)
    if not re.fullmatch(r"[a-z0-9 @,.!?]+", text) or _UNCERTAIN.search(text):
        return True
    if re.search(r"[0-9][,.][0-9]", text):
        return True
    rest, count = _MEASURE.subn(" grams ", text)
    if count > 1 or re.search("[0-9]", rest):
        return True
    words = set(re.findall("[a-z]+", rest))
    return bool(words - _ALLOWED)


def _matrix(features):
    x = np.asarray(features, dtype=np.float64)
    if (x.ndim != 2 or x.shape[1] != DIM or not len(x)
            or not np.isfinite(x).all()
            or not np.allclose(np.linalg.norm(x, axis=1), 1, atol=1e-5)):
        raise ValueError("Expected normalized sentence vectors")
    return x


class Ranker:
    def __init__(self, weights, bias):
        self.weights = np.asarray(weights, dtype=np.float64)
        self.bias = float(bias)
        if (self.weights.shape != (DIM,) or not np.isfinite(self.weights).all()
                or not np.isfinite(self.bias)):
            raise ValueError("Invalid ranking parameters")

    @classmethod
    def fit(cls, vectors, labels, pairs):
        """Train on individual labels plus differences of positive/negative pairs."""
        import torch
        from torch.nn import functional as fn

        matrix = _matrix(vectors)
        if len(matrix) != len(labels) or set(labels) != set(CLASSES):
            raise ValueError("Both classes must be present and aligned")
        rows = np.asarray(pairs)
        if (rows.ndim != 2 or rows.shape[1] != 2 or not len(rows)
                or rows.dtype.kind not in "iu" or rows.min() < 0 or rows.max() >= len(labels)
                or len(np.unique(rows)) != rows.size
                or any(labels[a] != "lookup" or labels[b] != "decline" for a, b in rows)):
            raise ValueError("Expected disjoint positive and negative index pairs")
        x = torch.as_tensor(matrix)
        mean = x.mean(dim=0)
        x = x - mean
        delta = x[rows[:, 0]] - x[rows[:, 1]]
        y = torch.tensor([CLASSES.index(label) for label in labels])
        scale = len(y) / (len(CLASSES) * torch.bincount(y).to(x.dtype))
        weights = torch.zeros(DIM, dtype=x.dtype, requires_grad=True)
        bias = torch.zeros((), dtype=x.dtype, requires_grad=True)
        opt = torch.optim.LBFGS([weights, bias], max_iter=150, line_search_fn="strong_wolfe")

        def objective():
            opt.zero_grad()
            logits = x @ weights + bias
            point = fn.binary_cross_entropy_with_logits(
                logits, y.to(x.dtype), weight=scale[y], reduction="sum")
            order = fn.softplus(-(delta @ weights)).sum()
            # Equivalent to the two-column penalty on centered class weights.
            loss = point + order + 0.5 * PENALTY * weights.square().sum()
            loss.backward()
            return loss

        opt.step(objective)
        w = weights.detach()
        return cls(w.numpy(), (bias.detach() - mean @ w).item())

    def scores(self, vectors):
        logits = _matrix(vectors) @ self.weights + self.bias
        return np.exp(-np.logaddexp(0, -logits))

    def save(self, path):
        with Path(path).open("xb") as stream:
            np.savez(stream, weights=self.weights, bias=self.bias, classes=CLASSES)

    @classmethod
    def load(cls, path):
        with np.load(path, allow_pickle=False) as data:
            if tuple(data["classes"]) != CLASSES or data["bias"].shape != ():
                raise ValueError("Incompatible ranker")
            return cls(data["weights"], data["bias"].item())
