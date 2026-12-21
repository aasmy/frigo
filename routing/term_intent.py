"""Private English technique classification over a closed local catalog."""

from dataclasses import dataclass
import re

import numpy as np

from routing.dialogue import DIM, fit_balanced
from routing.technique import scores


LABELS = ("meaning", "example", "contrast", "other")
_ARITY = {"meaning": 1, "example": 1, "contrast": 2}
_UNSAFE = frozenset(
    "not no cannot never when before after howlong allergic allergy free "
    "instead replace without only should avoid safe safety".split()
)


@dataclass(frozen=True)
class Query:
    terms: tuple[str, ...]
    tokens: tuple[str, ...]

    @property
    def phrase(self):
        return " ".join("cooking technique" if w == "@" else w for w in self.tokens)


class Glossary:
    def __init__(self, entries):
        names = {}
        for term, aliases in entries:
            if not term or not aliases:
                raise ValueError("Expected a complete entry")
            for name in aliases:
                if (not re.fullmatch("[a-z]+(?: [a-z]+)*", name)
                        or names.setdefault(name, term) != term):
                    raise ValueError("Invalid or ambiguous technique")
        if not names:
            raise ValueError("Missing glossary")
        self._names = names
        alternatives = sorted(names, key=lambda w: (-len(w), w))
        self._match = re.compile(r"\b(?:" + "|".join(alternatives) + r")\b")

    def parse(self, question):
        if not isinstance(question, str) or not 1 <= len(question) <= 180:
            return None
        text = question.lower().replace("é", "e").replace("’", "'")
        text = text.replace("“", '"').replace("”", '"').replace("‘", "'")
        if not re.fullmatch(r"""[a-z ?!.,'"\-]+""", text):
            return None
        terms = []

        def record(match):
            terms.append(self._names[match[0]])
            return " @ "

        words = tuple(re.findall(r"[a-z]+|@", self._match.sub(record, text)))
        if not 1 <= len(terms) <= 2 or len(set(terms)) < len(terms):
            return None
        return Query(tuple(terms), words)


def vocabulary(rows, labels):
    if len(rows) != len(labels) or not rows or set(labels) != set(LABELS):
        raise ValueError("Expected aligned training labels")
    allowed = set()
    for query, label in zip(rows, labels):
        if label != "other":
            if not query or len(query.terms) != _ARITY[label]:
                raise ValueError("Invalid training subjects")
            allowed.update(query.tokens)
    return frozenset(allowed) - _UNSAFE


def proposal(row, probabilities, allowed):
    p = np.asarray(probabilities)
    if (p.shape != (len(LABELS),) or not np.isfinite(p).all()
            or (p < 0).any() or not np.isclose(p.sum(), 1.0)):
        raise ValueError("Invalid probabilities")
    index = int(p.argmax())
    label = LABELS[index]
    if (not row or len(row.terms) != _ARITY.get(label)
            or not allowed.issuperset(row.tokens)):
        return None, 0.0
    return label, float(p[index])


def train(features, rows, labels, folds):
    """Choose the strict cutoff using predictions from withheld families."""
    x = np.asarray(features)
    n = len(rows)
    if (x.shape != (n, DIM) or not np.isfinite(x).all()
            or not np.allclose(np.linalg.norm(x, axis=1), 1, atol=1e-5)
            or len(folds) != n or len(set(folds)) < 2):
        raise ValueError("Expected normalized features in grouped folds")
    allowed = vocabulary(rows, labels)
    groups = {}
    for r, y, group in zip(rows, labels, folds):
        if not r or groups.setdefault(r.tokens, (y, group)) != (y, group):
            raise ValueError("Ambiguous label or split mask")
    held = np.zeros((n, len(LABELS)))
    threshold = 0.80
    for group in sorted(set(folds)):
        keep = [i for i, f in enumerate(folds) if f != group]
        test = [i for i, f in enumerate(folds) if f == group]
        subset = [labels[i] for i in keep]
        known = vocabulary([rows[i] for i in keep], subset)
        head = fit_balanced(x[keep], subset, LABELS)
        held[test] = scores(x[test], *head, LABELS)
        for i in test:
            predicted, confidence = proposal(rows[i], held[i], known)
            if predicted != labels[i]:
                threshold = max(threshold, confidence)
    return fit_balanced(x, labels, LABELS), allowed, threshold, held
