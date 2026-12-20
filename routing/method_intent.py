"""Offline classification of questions about one explicitly named recipe."""

from collections import Counter
from pathlib import Path

import numpy as np

from routing.recipe_phrases import _words


LABELS = ("method", "pantry", "side", "detail", "share", "change", "amount")
CUTOFF = 0.9


class Subjects:
    """Replace a whole dish and its listed products, keeping their positions."""

    def __init__(self, menu):
        self.titles = {}
        self.products = {}
        for dish in menu:
            title = _words(dish.title)
            products = [_words(name) for name in dish.ingredients]
            if not dish.id or not title or not products or not all(products):
                raise ValueError("Empty recipe field")
            if dish.id in self.titles:
                raise ValueError("Duplicate title key")
            self.titles[dish.id] = title
            self.products[dish.id] = sorted(products, key=len, reverse=True)

    def mask(self, text):
        if not isinstance(text, str) or not 1 <= len(text) <= 180:
            return None
        words = _words(text)
        hits = [(key, i, i + len(title))
                for key, title in self.titles.items()
                for i in range(len(words) - len(title) + 1)
                if words[i:i + len(title)] == title]
        if len(hits) != 1:
            return None
        dish, start, end = hits[0]

        def replace(segment):
            i = 0
            while i < len(segment):
                for product in self.products[dish]:
                    if segment[i:i + len(product)] == product:
                        yield "@product"
                        i += len(product)
                        break
                else:
                    yield segment[i]
                    i += 1

        return dish, (*replace(words[:start]), "@dish", *replace(words[end:]))


def _features(tokens):
    if not tokens or tokens.count("@dish") != 1:
        raise ValueError("Expected one masked dish")
    seq = ("^", *tokens, "$")
    return {" ".join(seq[i:i + width])
            for width in (1, 2, 3)
            for i in range(len(seq) - width + 1)}


class Intent:
    """Sparse linear classifier. A method prediction still needs product checks."""

    def __init__(self, vocab, weights):
        self.index = {term: i for i, term in enumerate(vocab)}
        self.weights = np.asarray(weights, dtype=np.float64)
        if (not vocab or len(self.index) != len(vocab)
                or self.weights.shape != (len(vocab), len(LABELS))
                or not np.isfinite(self.weights).all()):
            raise ValueError("Inconsistent model")

    @classmethod
    def fit(cls, examples, *, penalty=0.1):
        import torch

        if not np.isfinite(penalty) or penalty <= 0:
            raise ValueError("Expected a positive penalty")
        counts = Counter(label for _, label in examples)
        if set(counts) != set(LABELS):
            raise ValueError("Missing or unexpected intent")
        # Collapse repeated masks so new recipe names do not increase the
        # influence of one wording. Reject contradictory training labels.
        unique = {}
        for tokens, label in examples:
            if unique.setdefault(tokens, label) != label:
                raise ValueError("Contradictory task labels")
        features = [_features(tokens) for tokens in unique]
        vocab = sorted(set().union(*features))
        index = {name: i for i, name in enumerate(vocab)}
        ij = [(i, index[f]) for i, row in enumerate(features) for f in sorted(row)]
        size = (len(unique), len(vocab))
        x = torch.sparse_coo_tensor(
            torch.tensor(ij).T, torch.ones(len(ij), dtype=torch.float64), size,
            check_invariants=True,
        ).coalesce()
        y = torch.tensor([LABELS.index(label) for label in unique.values()])
        scale = len(y) / (len(LABELS) * torch.bincount(y).double())
        w = torch.zeros(len(vocab), len(LABELS), dtype=torch.float64, requires_grad=True)
        opt = torch.optim.LBFGS([w], max_iter=120, line_search_fn="strong_wolfe")

        def loss():
            opt.zero_grad()
            scores = torch.sparse.mm(x, w)
            objective = torch.nn.functional.cross_entropy(
                scores, y, weight=scale, reduction="sum",
            ) + penalty * w.square().sum() / 2
            objective.backward()
            return objective

        opt.step(loss)
        return cls(vocab, w.detach().numpy())

    def scores(self, tokens):
        ids = sorted(self.index[f] for f in _features(tokens) if f in self.index)
        scores = self.weights[ids].sum(axis=0)
        probs = np.exp(scores - scores.max())
        return probs / probs.sum()

    def classify(self, tokens):
        scores = self.scores(tokens)
        best = int(scores.argmax())
        return LABELS[best] if scores[best] >= CUTOFF else None

    def save(self, path):
        with Path(path).open("xb") as stream:
            np.savez_compressed(stream, labels=LABELS, vocab=list(self.index),
                                weights=self.weights)

    @classmethod
    def load(cls, path):
        with np.load(path, allow_pickle=False) as data:
            if tuple(data["labels"]) != LABELS:
                raise ValueError("Incompatible task labels")
            return cls(data["vocab"].tolist(), data["weights"])
