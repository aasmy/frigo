"""Offline comparison of English recipe selection and request eligibility."""
import re

import numpy as np

from routing.dialogue import DIM, features
from routing.dish_selector import CLASSES, evidence


# Only remove complete request phrases. Never discard an arbitrary adjective,
# ingredient, modifier, restriction, time or amount to obtain a match.
_OPENING = re.compile(
    r"^(?:would you mind|(?:can|could|would) you help (?:me|us)|"
    r"help (?:me|us)|any chance (?:of|you (?:have|could show me))|"
    r"(?:i am|i'm|we are|we're) (?:in the mood for|thinking of|hoping to make)|"
    r"(?:i|we) (?:could go for|would love to try)|let's (?:try|make)|"
    r"(?:could|may|can) (?:i|we) see|(?:can|could) you teach (?:me|us) how to) "
)
_WORDING = re.compile(
    r"\b(?:from scratch|the full recipe|a recipe (?:that|which) uses|"
    r"made (?:with|using)|how to make|step[ -]by[ -]step|a way to make|"
    r"putting together|a little help (?:making|with))\b"
)
_CONFLICT = re.compile(
    r"\b(?:time|after|out of|use up|do (?:i|we) have|what (?:i|we) have|"
    r"(?:i|we) (?:still )?have|can you share (?!a |the |your )|"
    r"(?:how|what) (?:do|can|could|would) (?:i|we) keep)\b"
)


def expanded_evidence(question):
    if not isinstance(question, str) or not 1 <= len(question) <= 200:
        return None
    text = " ".join(question.lower().replace("’", "'").split())
    text = re.sub(r"\bone more time\b", "again", text)
    if _CONFLICT.search(text):
        return None
    text = _OPENING.sub("", text)
    text = _WORDING.sub(" ", text)
    text = re.sub(r"\b(?:showing|sharing|finding|getting)\b", "show", text)
    return evidence(text)


class RecipeScreen:
    """Return a probability of a supported recipe request, never a food value."""

    def __init__(self, weights, bias):
        self.weights = np.asarray(weights, dtype=np.float64)
        self.bias = np.asarray(bias, dtype=np.float64)
        if (self.weights.shape != (DIM, 2) or self.bias.shape != (2,)
                or not np.isfinite(self.weights).all() or not np.isfinite(self.bias).all()):
            raise ValueError("Invalid request parameters")

    @classmethod
    def load(cls, path):
        with np.load(path, allow_pickle=False) as data:
            if tuple(data["labels"]) != ("decline", "recipe"):
                raise ValueError("Invalid request label order")
            return cls(data["weights"], data["bias"])

    def probability(self, vector):
        x = features([vector], [None], False)[0]
        logits = x @ self.weights + self.bias
        if not np.isfinite(logits).all():
            raise ValueError("Invalid request scores")
        scores = np.exp(logits - logits.max())
        return float(scores[1] / scores.sum())


def suggest(question, vector, selector, screen, *, unanswered):
    """Allow only corroborated choices on plain unanswered turns."""
    if unanswered is not True:
        return None
    dish = expanded_evidence(question)
    if dish is None or screen.probability(vector) < 0.75:
        return None
    scores = selector.scores(vector)
    winner = int(scores.argmax())
    if (CLASSES[winner] == dish and scores[winner] >= 0.70
            and scores[winner] - np.sort(scores)[-2] >= 0.35):
        return dish
    return None
