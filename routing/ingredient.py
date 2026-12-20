"""Offline English span experiment. No quantities, answers or actions."""
from dataclasses import dataclass
from pathlib import Path
import re

import numpy as np

from routing.dialogue import DIM, fit_balanced

CLASSES = ("decline", "lookup")
VIEWS = ("sentence", "masked")
_NAME = re.compile("[a-z]+(?:[ -][a-z]+)*")
_NUTRIENT = r"(?:energy|calories|protein|fat|carbohydrates?|carbs|fiber|fibre|sodium|nutrition|macros)"
_AMOUNT = r"[1-9][0-9]{0,3} *(?:grams?|g)"
_FOOD = r"(?:(?:the|my|some|a|an) )?(?:edible )?(?:fresh |raw )?@"
_OPEN = (
    r"(?:please |(?:could|can|would) you |(?:i need|i want|i'd like) )?"
    r"(?:(?:show|tell|give) me |find |calculate |check |look up )?"
    r"(?:how (?:many|much) |what(?:'s| is| are) )?(?:the )?"
)
_LOOKUP = re.compile(
    rf"(?:{_OPEN}{_NUTRIENT}(?: content| count| facts)?"
    rf"(?: (?:is|are)(?: there)?)? (?:in |for |of |from )?"
    rf"(?:{_AMOUNT} (?:of )?)?{_FOOD}"
    rf"|{_FOOD}(?: weighs?| weighing| weighed)?(?: {_AMOUNT})?[, ]+"
    rf"{_OPEN}{_NUTRIENT}(?: content| count| facts)?)"
    r"(?: please| for me)?[.?!]?"
)


@dataclass(frozen=True)
class Mention:
    start: int
    end: int

    def mask(self, text):
        return text[:self.start] + "@" + text[self.end:]


class Lexicon:
    """Whole names only. If another label extends outside the longest, abstain."""

    def __init__(self, names):
        names = set(names)
        if not names or any(not _NAME.fullmatch(name) for name in names):
            raise ValueError("Invalid ingredient names")
        # Look ahead to catch overlapping phrases starting at different words.
        alternatives = "|".join(sorted(names, key=lambda n: (-len(n), n)))
        self.matches = re.compile(
            rf"(?<![\w-])(?=({alternatives})(?![\w-]))", re.IGNORECASE | re.ASCII)

    def find(self, question):
        if not isinstance(question, str) or not 1 <= len(question) <= 300:
            return None
        if not question.replace("’", "'").isascii() or "@" in question:
            return None
        spans = [Mention(*m.span(1)) for m in self.matches.finditer(question)]
        if not spans:
            return None
        return spans[0] if all(s.end <= spans[0].end for s in spans) else None

    def views(self, question):
        span = self.find(question)
        if span is None:
            return None
        masked = span.mask(question)
        return question, masked.replace("@", "ingredient")

    def evidence(self, question):
        span = self.find(question)
        if span is None:
            return None
        masked = span.mask(question).lower().replace("’", "'")
        return span if _LOOKUP.fullmatch(" ".join(masked.split())) else None


def _vectors(x):
    x = np.asarray(x, dtype=np.float64)
    if (x.ndim != 3 or x.shape[1:] != (len(VIEWS), DIM) or not len(x)
            or not np.isfinite(x).all()
            or not np.allclose(np.linalg.norm(x, axis=2), 1, atol=1e-5)):
        raise ValueError("Expected two normalized vectors per question")
    return x


class Context:
    def __init__(self, weights, bias):
        self.weights = np.asarray(weights, dtype=np.float64)
        self.bias = np.asarray(bias, dtype=np.float64)
        if (self.weights.shape != (len(VIEWS), DIM, len(CLASSES))
                or self.bias.shape != (len(VIEWS), len(CLASSES))
                or not np.isfinite(self.weights).all() or not np.isfinite(self.bias).all()):
            raise ValueError("Invalid span classifier")

    @classmethod
    def fit(cls, vectors, labels):
        x = _vectors(vectors)
        heads = [fit_balanced(x[:, i], labels, CLASSES) for i in range(len(VIEWS))]
        return cls(*zip(*heads))

    def scores(self, vectors):
        x = _vectors(vectors)
        values = np.einsum("nvd,vdc->nvc", x, self.weights) + self.bias
        p = np.exp(values - values.max(axis=2, keepdims=True))
        return (p / p.sum(axis=2, keepdims=True))[:, :, 1]

    def save(self, path):
        with Path(path).open("xb") as stream:
            np.savez(stream, weights=self.weights, bias=self.bias, views=VIEWS, classes=CLASSES)

    @classmethod
    def load(cls, path):
        with np.load(path, allow_pickle=False) as data:
            if tuple(data["views"]) != VIEWS or tuple(data["classes"]) != CLASSES:
                raise ValueError("Incompatible span classifier")
            return cls(data["weights"], data["bias"])


def proposals(lexicon, question, probabilities):
    """Record each comparator independently, including unfiltered failures."""
    p = np.asarray(probabilities, dtype=np.float64)
    if (p.shape != (len(VIEWS),) or not np.isfinite(p).all()
            or p.min() < 0 or p.max() > 1):
        raise ValueError("Expected valid probabilities")
    span = lexicon.find(question)
    guarded = lexicon.evidence(question)
    return {
        "lexicon": span, "evidence": guarded,
        "sentence": span if p[0] >= 0.5 else None,
        "masked": span if p[1] >= 0.5 else None,
        "average": span if p.mean() >= 0.5 else None,
        "agree": span if p.min() >= 0.8 else None,
        "strict": guarded if p.min() >= 0.8 else None,
    }
