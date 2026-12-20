"""Two compact English topic classifiers for offline evaluation only."""
import base64
from collections import Counter
import json
import math
from pathlib import Path
import re

import numpy as np

from routing.dialogue import LABELS
from routing.recovery import DESTINATIONS

KINDS = ("words", "spans")
_TOKEN = re.compile("[a-z]+|[0-9]+")
_LIMIT = 1024 * 1024


def terms(question, kind):
    if (kind not in KINDS or not isinstance(question, str)
            or not 1 <= len(question) <= 500):
        raise ValueError("Invalid question or extractor")
    words = ["#" if w.isdigit() else w for w in _TOKEN.findall(question.lower())]
    if not words:
        raise ValueError("No English tokens")
    if kind == "words":
        return set(words).union(a + " " + b for a, b in zip(words, words[1:]))
    result = set()
    for word in words:
        padded = "^" + word + "$"
        for width in range(3, 6):
            result.update(padded[i:i + width] for i in range(len(padded) - width + 1))
    return result


def _check(kind, vocabulary, weights, bias):
    if (kind not in KINDS or not vocabulary
            or any(type(t) is not str or not t for t in vocabulary)
            or tuple(sorted(set(vocabulary))) != tuple(vocabulary)
            or weights.shape != (len(vocabulary), len(LABELS))
            or bias.shape != (len(LABELS),)
            or not np.isfinite(weights).all() or not np.isfinite(bias).all()):
        raise ValueError("Invalid topic classifier")


class Head:
    def __init__(self, kind, vocabulary, weights, bias):
        self.weights = np.asarray(weights, dtype=np.float64)
        self.bias = np.asarray(bias, dtype=np.float64)
        _check(kind, vocabulary, self.weights, self.bias)
        self.kind = kind
        self.vocabulary = tuple(vocabulary)
        self.lookup = {t: i for i, t in enumerate(vocabulary)}

    def scores(self, question):
        indices = sorted(self.lookup[t] for t in terms(question, self.kind)
                         if t in self.lookup)
        if not indices:
            return np.full(len(LABELS), 1 / len(LABELS))
        values = self.bias + self.weights[indices].sum(axis=0) / math.sqrt(len(indices))
        p = np.exp(values - values.max())
        return p / p.sum()

    def export(self, path):
        scales = np.max(np.abs(self.weights), axis=0) / 127
        scales[scales == 0] = 1.0
        values = np.rint(self.weights / scales).clip(-127, 127).astype(np.int8)
        payload = dict(version=1, kind=self.kind, labels=LABELS,
                       vocabulary=self.vocabulary, bias=self.bias.tolist(),
                       scales=scales.tolist(),
                       data=base64.b64encode(values.tobytes()).decode("ascii"))
        raw = json.dumps(payload, allow_nan=False, separators=(",", ":")).encode("ascii")
        if len(raw) > _LIMIT:
            raise ValueError("File too large")
        with Path(path).open("xb") as f:
            f.write(raw)

    @classmethod
    def load(cls, path):
        with Path(path).open("rb") as f:
            raw = f.read(_LIMIT + 1)
        if len(raw) > _LIMIT:
            raise ValueError("File too large")
        try:
            obj = json.loads(raw)
            if (obj["version"] != 1 or obj["labels"] != list(LABELS)
                    or not isinstance(obj["vocabulary"], list)):
                raise ValueError("Incompatible file")
            scale = np.asarray(obj["scales"], dtype=np.float64)
            bias = np.asarray(obj["bias"], dtype=np.float64)
            if (scale.shape != (len(LABELS),) or not np.isfinite(scale).all()
                    or (scale <= 0).any() or (scale > 100).any()
                    or (np.abs(bias) > 100).any()):
                raise ValueError("Invalid parameters")
            data = base64.b64decode(obj["data"], validate=True)
            weights = np.frombuffer(data, dtype=np.int8).reshape(-1, len(LABELS))
            if (weights == -128).any():
                raise ValueError("Unexpected coefficient")
            return cls(obj["kind"], obj["vocabulary"], weights * scale, bias)
        except (KeyError, TypeError, OverflowError) as exc:
            raise ValueError("Invalid classifier file") from exc


def offer(words, spans, *, unanswered):
    if unanswered is not True:
        return None
    choices = []
    for scores in (words, spans):
        p = np.asarray(scores, dtype=np.float64)
        if (p.shape != (len(LABELS),) or not np.isfinite(p).all()
                or (p < 0).any() or (p > 1).any() or not np.isclose(p.sum(), 1)):
            raise ValueError("Invalid topic scores")
        winner = LABELS[p.argmax()]
        reject = sum(v for k, v in zip(LABELS, p) if k not in DESTINATIONS)
        if winner not in DESTINATIONS or p.max() < 0.80 or reject >= 0.10:
            return None
        choices.append(winner)
    return choices[0] if choices[0] == choices[1] else None


def fit(questions, labels, kind):
    import torch

    if len(questions) != len(labels) or set(labels) != set(LABELS):
        raise ValueError("Expected one topic per question and all topics")
    rows = [terms(q, kind) for q in questions]
    frequency = Counter(t for row in rows for t in row)
    vocab = sorted(t for t, count in frequency.items() if count >= 3)
    lookup = {t: i for i, t in enumerate(vocab)}
    if not lookup:
        raise ValueError("No shared input features")
    x, y, values = [], [], []
    for i, row in enumerate(rows):
        cols = sorted(lookup[t] for t in row if t in lookup)
        if cols:
            x.extend([i] * len(cols))
            y.extend(cols)
            values.extend([1 / math.sqrt(len(cols))] * len(cols))
    matrix = torch.sparse_coo_tensor(
        np.array([x, y]), np.array(values), (len(labels), len(vocab)),
        is_coalesced=True, check_invariants=True)
    target = torch.tensor([LABELS.index(lab) for lab in labels])
    balance = len(labels) / (len(LABELS) * torch.bincount(target).double())
    weights = torch.zeros((len(vocab), len(LABELS)), dtype=torch.float64, requires_grad=True)
    bias = torch.zeros(len(LABELS), dtype=torch.float64, requires_grad=True)
    optimizer = torch.optim.LBFGS([weights, bias], max_iter=150, line_search_fn="strong_wolfe")

    def loss():
        optimizer.zero_grad()
        scores = torch.sparse.mm(matrix, weights) + bias
        cost = torch.nn.functional.cross_entropy(
            scores, target, weight=balance, reduction="sum") + 0.04 * weights.square().sum()
        if not torch.isfinite(cost):
            raise ValueError("Non-finite cost")
        cost.backward()
        return cost

    optimizer.step(loss)
    return Head(kind, vocab, weights.detach().numpy(), bias.detach().numpy())
