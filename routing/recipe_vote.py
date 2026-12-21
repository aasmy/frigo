"""Offline English method scores on masked, bounded recipe questions."""
from collections import Counter
import json
import math
from pathlib import Path

import numpy as np

from routing.method_intent import _features


_CUES = frozenset(
    "make cook prepare recipe method process steps technique instructions "
    "directions cooking making preparing assemble assembly".split()
)
_DENY = frozenset(
    "no not never without avoid skip instead stop enough under over "
    "vegan vegetarian halal pescatarian only except".split()
)
_LINKS = frozenset("with using featuring including and".split())


def eligible(tokens, words):
    """Unknown text or ambiguous ingredients cannot be hidden by a score."""
    if (tokens.count("@dish") != 1 or _CUES.isdisjoint(tokens)
            or not _DENY.isdisjoint(tokens)):
        return False
    for index, token in enumerate(tokens):
        if token == "@product":
            if index == 0 or tokens[index - 1] not in _LINKS:
                return False
        elif token != "@dish" and token not in words:
            return False
    return True


def features(tokens):
    values = _features(tokens)
    split = tokens.index("@dish")
    values.update("< " + word for word in tokens[:split])
    values.update("> " + word for word in tokens[split + 1:])
    return values


def examples(rows):
    """Group aliases and all variations of one question before evaluation."""
    result = {}
    for tokens, label, fold in rows:
        tokens = tuple(tokens)
        if (not tokens or tokens.count("@dish") != 1 or type(label) is not bool
                or type(fold) is not int or fold < 0):
            raise ValueError("Invalid masked case")
        if result.setdefault(tokens, (label, fold)) != (label, fold):
            raise ValueError("Conflicting examples or leakage across folds")
    if len({fold for _, fold in result.values()}) < 2:
        raise ValueError("Need held-out folds")
    return result


class RecipeVote:
    """Integer accumulation permits identical decisions without a tensor runtime."""

    def __init__(self, words, coefficients, scale, threshold):
        self.words = frozenset(words)
        self.coefficients = dict(coefficients)
        self.scale, self.threshold = float(scale), float(threshold)
        if (not self.words or not self.coefficients or not math.isfinite(self.scale)
                or self.scale <= 0 or not 0.8 <= self.threshold <= 1
                or any(type(w) is not str or not w.isalpha() for w in self.words)
                or any(type(k) is not str or not k or type(v) is not int
                       or not -127 <= v <= 127 for k, v in self.coefficients.items())):
            raise ValueError("Invalid method score table")

    def score(self, tokens):
        count = sum(self.coefficients.get(f, 0) for f in features(tokens))
        return 1 / (1 + math.exp(max(-700, min(700, -self.scale * count))))

    def accepts(self, tokens):
        return eligible(tokens, self.words) and self.score(tokens) > self.threshold

    def save(self, path):
        data = dict(version=1, words=sorted(self.words), weights=self.coefficients,
                    scale=self.scale, threshold=self.threshold)
        with Path(path).open("x", encoding="utf8") as file:
            json.dump(data, file, allow_nan=False, separators=(",", ":"))

    @classmethod
    def load(cls, path):
        with Path(path).open(encoding="utf8") as file:
            data = json.load(file)
        if data["version"] != 1:
            raise ValueError("Unknown score format")
        return cls(data["words"], data["weights"], data["scale"], data["threshold"])

    @classmethod
    def _fit(cls, rows, targets, threshold):
        import torch
        counts = Counter(rows.values())
        if set(counts) != {False, True}:
            raise ValueError("Both labels required")
        words = {word for tokens in rows if rows[tokens]
                 for word in tokens if word.isalpha()}
        bags = [features(tokens) for tokens in rows]
        frequency = Counter(f for bag in bags for f in bag)
        vocab = sorted(f for f, count in frequency.items() if count >= 2)
        index = {f: i for i, f in enumerate(vocab)}
        entries = [(i, index[f]) for i, bag in enumerate(bags)
                   for f in sorted(bag) if f in index]
        x = torch.sparse_coo_tensor(
            torch.tensor(entries).T, torch.ones(len(entries), dtype=torch.float64),
            (len(rows), len(index)), check_invariants=True, is_coalesced=True)
        y = torch.tensor([targets[t] for t in rows], dtype=torch.float64)
        balance = torch.tensor([len(rows) / (2 * counts[label])
                                for label in rows.values()], dtype=torch.float64)
        w = torch.zeros((len(index), 1), dtype=torch.float64, requires_grad=True)
        optimizer = torch.optim.LBFGS([w], max_iter=120, line_search_fn="strong_wolfe")

        def objective():
            optimizer.zero_grad()
            logits = torch.sparse.mm(x, w)[:, 0]
            cost = torch.nn.functional.binary_cross_entropy_with_logits(
                logits, y, weight=balance, reduction="sum") + 0.08 * w.square().sum()
            if not torch.isfinite(cost):
                raise ValueError("Invalid objective")
            cost.backward()
            return cost

        optimizer.step(objective)
        weights = w[:, 0].detach().numpy()
        scale = float(np.max(np.abs(weights))) / 127 or 1.0
        values = np.rint(weights / scale).astype(int).tolist()
        return cls(words, dict(zip(vocab, values, strict=True)), scale, threshold)

    @classmethod
    def fit(cls, data, teacher=None):
        groups = examples(data)
        if teacher is not None and (
            teacher.keys() != groups.keys()
            or any(not 0 <= p <= 1 for p in teacher.values())
        ):
            raise ValueError("Expected an aligned teacher probability per mask")
        labels = {k: value[0] for k, value in groups.items()}
        targets = {k: float(y) if teacher is None else 0.85 * y + 0.15 * teacher[k]
                   for k, y in labels.items()}
        held = {}
        for fold in sorted({f for y, f in groups.values()}):
            train = {k: y for k, (y, f) in groups.items() if f != fold}
            model = cls._fit(train, targets, 0.8)
            for tokens in groups:
                if tokens not in train:
                    held[tokens] = (model.score(tokens), eligible(tokens, model.words))
        threshold = max([0.8] + [s for k, (s, ok) in held.items() if ok and not labels[k]])
        return cls._fit(labels, targets, threshold), held
