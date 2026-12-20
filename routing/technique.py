"""Private English cooking problem trial. Predictions are IDs, never advice."""
from collections import Counter
import re

import numpy as np

from routing.compact import terms
from routing.dialogue import fit_balanced

LABELS = ("other", "cheese", "tomato", "carrot", "egg", "mash", "beans", "pasta", "mushroom")
BINARY = ("other", "technique")
_EVIDENCE = {
    "cheese": (r"(?:cheese|cheesy|cheddar)", r"(?:sauce|dip|mac)", r"(?:grain\w*|curdl\w*|split\w*|lump\w*|clump\w*|grit\w*|oil\w*|separat\w*|smooth\w*)"),
    "tomato": (r"tomato", r"(?:soup|bisque)", r"(?:cream\w*|smooth\w*|silk\w*|richer|velvet\w*|thicken\w*|watery|thin)"),
    "carrot": (r"carrots?", r"(?:roast\w*|oven)", r"(?:season\w*|spic\w*|flavou?r\w*|bland|dull|boring|tastier|herbs?)"),
    "egg": (r"eggs?", r"scrambl\w*", r"(?:soft\w*|rubber\w*|tough\w*|chew\w*|tender|dry\w*|fluff\w*|overcook\w*)"),
    "mash": (r"mash\w*", r"(?:potato\w*|pie)", r"(?:golden|crisp\w*|brown\w*|crust\w*|crunch\w*|pale)"),
    "beans": (r"beans?", r"(?:season\w*|bland|dull|boring|flavou?r\w*|tast\w*|spic\w*)"),
    "pasta": (r"(?:pasta|spaghetti|penne|macaroni|linguine|fettuccine)", r"(?:stick\w*|stuck|glu\w*|clump\w*|separat\w*)"),
    "mushroom": (r"mushrooms?", r"(?:brown\w*|steam\w*|soggy|water\w*|sear\w*|golden|pale)"),
}
_PATTERNS = {key: tuple(re.compile(r"\b" + p + r"\b") for p in patterns)
             for key, patterns in _EVIDENCE.items()}


def evidence(question):
    text = question.lower()
    hits = [topic for topic, patterns in _PATTERNS.items() if all(p.search(text) for p in patterns)]
    return hits[0] if len(hits) == 1 else "other"


def vocabulary(questions):
    counts = Counter(t for q in questions for t in terms(q, "words"))
    return sorted(t for t, count in counts.items() if count >= 5)


def matrix(questions, vocab):
    if not vocab or sorted(set(vocab)) != list(vocab):
        raise ValueError("Invalid technique vocabulary")
    lookup = {term: i for i, term in enumerate(vocab)}
    x = np.zeros((len(questions), len(vocab)), dtype=np.float64)
    for i, q in enumerate(questions):
        ids = [lookup[t] for t in terms(q, "words") if t in lookup]
        if ids:
            x[i, ids] = 1 / np.sqrt(len(ids))
    return x


def train(questions, vectors, labels):
    encoded = np.asarray(vectors, dtype=np.float64)
    if encoded.shape != (len(questions), 384):
        raise ValueError("Expected one frozen vector per question")
    vocab = vocabulary(questions)
    gate = ["technique" if tag != "other" else "other" for tag in labels]
    return vocab, {
        "lexical": fit_balanced(matrix(questions, vocab), labels, LABELS),
        "semantic": fit_balanced(encoded, labels, LABELS),
        "gate": fit_balanced(encoded, gate, BINARY),
    }


def scores(features, weights, bias, classes):
    features, weights, bias = (np.asarray(x, dtype=np.float64) for x in (features, weights, bias))
    if (features.ndim != 2 or weights.shape != (features.shape[1], len(classes))
            or bias.shape != (len(classes),)):
        raise ValueError("Incompatible technique score dimensions")
    logits = features @ weights + bias
    if not np.isfinite(logits).all():
        raise ValueError("Invalid technique score")
    p = np.exp(logits - logits.max(axis=1, keepdims=True))
    return p / p.sum(axis=1, keepdims=True)


def decide(question, lexical, semantic, gate):
    def top(values, labels):
        p = np.asarray(values, dtype=np.float64)
        if (p.shape != (len(labels),) or not np.isfinite(p).all() or (p < 0).any()
                or (p > 1).any() or not np.isclose(p.sum(), 1)):
            raise ValueError("Invalid probabilities")
        return labels[p.argmax()] if p.max() >= 0.80 else "other"

    a = top(lexical, LABELS)
    b = top(semantic, LABELS)
    c = evidence(question)
    allowed = top(gate, BINARY) == "technique"
    return dict(lexical=a, semantic=b, evidence=c, gated=c if allowed else "other",
                consensus=c if allowed and a == b == c else "other")
