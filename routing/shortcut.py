"""Offline comparison of meaning and wording for English shortcut suggestions."""
from collections import Counter
from dataclasses import dataclass
from pathlib import Path
import re
import unicodedata

import numpy as np

from routing.dialogue import DIM, LABELS, features
from routing.recovery import DESTINATIONS

LEXICAL_SCALE = 0.35


def terms(question):
    if not isinstance(question, str) or not question.strip():
        raise ValueError("Expected a question")
    text = unicodedata.normalize("NFKC", question).casefold().replace("’", "'")
    words = re.findall(r"[a-z]+(?:'[a-z]+)?|[0-9]+", text)
    words = ["#" if word.isdigit() else word for word in words]
    return set(words).union(a + " " + b for a, b in zip(words, words[1:]))


def vocabulary(questions):
    counts = Counter(term for question in questions for term in terms(question))
    return tuple(sorted(k for k, count in counts.items() if count >= 3))


def _lexical(questions, vocab):
    lookup = {word: i for i, word in enumerate(vocab)}
    rows, cols, values = [], [], []
    for i, question in enumerate(questions):
        indices = sorted(lookup[word] for word in terms(question) if word in lookup)
        if indices:
            rows.extend([i] * len(indices))
            cols.extend(indices)
            values.extend([LEXICAL_SCALE / np.sqrt(len(indices))] * len(indices))
    return (np.array(rows, dtype=np.int64), np.array(cols, dtype=np.int64),
            np.array(values, dtype=np.float64))


@dataclass
class Selector:
    vocab: tuple
    weights: np.ndarray
    bias: np.ndarray

    def __post_init__(self):
        self.weights = np.asarray(self.weights, dtype=np.float64)
        self.bias = np.asarray(self.bias, dtype=np.float64)
        if (tuple(sorted(set(self.vocab))) != self.vocab
                or not all(isinstance(t, str) and t for t in self.vocab)
                or self.weights.shape != (DIM + len(self.vocab), len(LABELS))
                or self.bias.shape != (len(LABELS),)
                or not np.isfinite(self.weights).all()
                or not np.isfinite(self.bias).all()):
            raise ValueError("Invalid selector parameters")

    def save(self, path):
        with Path(path).open("xb") as stream:
            np.savez_compressed(stream, labels=LABELS, scale=LEXICAL_SCALE,
                                vocabulary=np.array(self.vocab, dtype=str),
                                weights=self.weights, bias=self.bias)

    @classmethod
    def load(cls, path):
        with np.load(path, allow_pickle=False) as saved:
            if (tuple(saved["labels"]) != LABELS
                    or saved["scale"].item() != LEXICAL_SCALE):
                raise ValueError("Incompatible shortcut selector")
            return cls(tuple(saved["vocabulary"].tolist()), saved["weights"], saved["bias"])

    def scores(self, questions, vectors):
        matrix = features(vectors, [None] * len(questions), False)
        rows, cols, values = _lexical(questions, self.vocab)
        logits = matrix @ self.weights[:DIM] + self.bias
        np.add.at(logits, rows, values[:, None] * self.weights[DIM + cols])
        if not np.isfinite(logits).all():
            raise ValueError("Invalid shortcut scores")
        scores = np.exp(logits - logits.max(axis=1, keepdims=True))
        return scores / scores.sum(axis=1, keepdims=True)


def offer(combined, semantic, *, unanswered):
    """Return a navigation key only after an explicit generic fallback."""
    if unanswered is not True:
        return None
    choices = []
    for scores, minimum in ((combined, 0.75), (semantic, 0.60)):
        row = np.asarray(scores, dtype=np.float64)
        if (row.shape != (len(LABELS),) or not np.isfinite(row).all()
                or (row < 0).any() or (row > 1).any() or not np.isclose(row.sum(), 1)):
            raise ValueError("Invalid topic distribution")
        winner = LABELS[row.argmax()]
        rejected = sum(p for label, p in zip(LABELS, row) if label not in DESTINATIONS)
        if winner not in DESTINATIONS or row.max() < minimum or rejected > 0.12:
            return None
        choices.append(winner)
    return choices[0] if choices[0] == choices[1] else None


def fit(questions, vectors, labels, *, lexical):
    """Keep the encoder fixed and fit a class-balanced linear topic selector."""
    import torch

    if len(questions) != len(labels) or set(labels) != set(LABELS):
        raise ValueError("Expected one label per question and all topics")
    matrix = features(vectors, [None] * len(questions), False)
    vocab = vocabulary(questions) if lexical else ()
    rows, cols, values = _lexical(questions, vocab)
    x = torch.from_numpy(matrix)
    extra = torch.sparse_coo_tensor(
        np.stack((rows, cols)), values, (len(labels), len(vocab)),
        is_coalesced=True, check_invariants=True)
    target = torch.tensor([LABELS.index(name) for name in labels])
    balance = len(labels) / (len(LABELS) * torch.bincount(target).double())
    w = torch.zeros((DIM + len(vocab), len(LABELS)), dtype=x.dtype, requires_grad=True)
    b = torch.zeros(len(LABELS), dtype=x.dtype, requires_grad=True)
    optimizer = torch.optim.LBFGS([w, b], max_iter=150, line_search_fn="strong_wolfe")

    def loss():
        optimizer.zero_grad()
        scores = x @ w[:DIM] + b
        if vocab:
            scores = scores + torch.sparse.mm(extra, w[DIM:])
        value = torch.nn.functional.cross_entropy(
            scores, target, weight=balance, reduction="sum") + 0.04 * w.square().sum()
        value.backward()
        return value

    optimizer.step(loss)
    return Selector(vocab, w.detach().numpy(), b.detach().numpy())
