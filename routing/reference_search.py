"""Offline English reference retrieval. Only return existing catalog names."""

import re

import numpy as np

from routing.dialogue import fit_balanced
from routing.lesson_search import eligible, encode, vocabulary
from routing.technique import scores


LABELS = ("other", "ingredients")
DISHES = (
    "greek salad", "pizza dough", "sourdough bread", "tomato sauce",
    "chantilly cream", "deviled eggs", "margherita pizza", "tabbouleh",
    "chocolate chip cookies", "bechamel sauce", "full english breakfast", "bread",
)
_DISH = re.compile(r"\b(?:" + "|".join(map(re.escape, DISHES)) + r")\b")
_OTHER = re.compile(
    r"\b(?:not|nothing|no|never|without|none|only|except|instead|swap|substitute|"
    r"avoid|omit|remove|missing|price|cost|cheap|equipment|appliances?|tools?|"
    r"ahead|keep|freeze|serve|photo|picture|pair|grams?|less|more|too|enough|"
    r"optional|measurements?|amounts?|quantities|exact|steps?|instructions?|"
    r"first|last|best|secret|main ingredient|top|send|save|pick up|shop|"
    r"contain(?:s)? (?!usually\b)|sugars?|nuts?|meat|dairy|eggs?|wheat|milk|"
    r"fridge|pantry|low|allergy|intoleran\w*|kids?|child)\b"
)
_EVIDENCE = re.compile(
    r"\b(?:ingredients|components|what.{0,48}(?:in|into|inside|need|use|put|"
    r"made|make|include|mix|contain|gather)|which (?:items|foods|things))\b"
)


def subject(question):
    if not eligible(question):
        return None
    found = _DISH.findall(question.lower())
    return found[0] if len(found) == 1 else None


def supported(question):
    if not subject(question):
        return False
    text = _DISH.sub("dish", question.lower())
    return bool(_EVIDENCE.search(text) and not _OTHER.search(text))


def proposal(question, probabilities, threshold, *, checked=False):
    p = np.asarray(probabilities, dtype=float)
    if (p.shape != (2,) or not np.isfinite(p).all() or (p < 0).any()
            or not np.isclose(p.sum(), 1) or not 0.80 <= threshold <= 1):
        raise ValueError("Invalid reference prediction")
    if p[1] <= threshold or not subject(question):
        return "other"
    if checked and not supported(question):
        return "other"
    return "ingredients"


def fit(rows, vectors=None):
    questions = [r["question"] for r in rows]
    labels = [r["label"] for r in rows]
    groups = {}
    for row in rows:
        if groups.setdefault(row["core"], row["fold"]) != row["fold"]:
            raise ValueError("Shared question in multiple folds")
    if len(set(groups.values())) < 2 or len(set(questions)) != len(rows):
        raise ValueError("Expected distinct questions and held-out folds")
    if vectors is not None:
        if (vectors.shape != (len(rows), 384) or not np.isfinite(vectors).all()
                or not np.allclose(np.linalg.norm(vectors, axis=1), 1, atol=1e-5)):
            raise ValueError("Invalid semantic features")

    def matrix(indices):
        if vectors is not None:
            return [], vectors
        words = vocabulary(questions[i] for i in indices)
        return words, encode(questions, words)

    held = np.zeros((len(rows), len(LABELS)))
    for fold in sorted(set(groups.values())):
        keep = [i for i, r in enumerate(rows) if r["fold"] != fold]
        test = [i for i, r in enumerate(rows) if r["fold"] == fold]
        _, x = matrix(keep)
        head = fit_balanced(x[keep], [labels[i] for i in keep], LABELS)
        held[test] = scores(x[test], *head, LABELS)
    threshold = max([0.80] + [
        float(p[1]) for q, p, label in zip(questions, held, labels)
        if label == "other" and subject(q)
    ])
    words, x = matrix(range(len(rows)))
    return fit_balanced(x, labels, LABELS), words, threshold, held
