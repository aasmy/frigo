"""Offline proposals for read-only follow-ups to an active recipe."""
import re

import numpy as np

from routing.dialogue import fit_balanced
from routing.lesson_search import encode, vocabulary
from routing.technique import scores


LABELS = ("other", "ingredients", "method", "missing", "available",
          "listed", "preferences")
ACTIONS = {
    "ingredients": "Show the ingredients for this recipe",
    "method": "Show the steps for this recipe",
    "missing": "What am I missing for this recipe",
    "available": "Which ingredients do I already have for this recipe",
    "listed": "Which of the ingredients are already on my shopping list",
    "preferences": "Does this recipe match my saved food preferences",
}
_VETO = re.compile(
    r"\b(?:no|nor|not|never|don't|can't|cannot|won't|without|only|except|"
    r"previous|another|other|new|instead|different|elsewhere|change|ignore|"
    r"serv\w*|ingredien\w* amounts?|weight|time|minutes?|temp\w*|how (?:many|much|long)|"
    r"just (?:a |the )?(?:final|first|last)|first|last|amount|enough|portion\w*|"
    r"avoid\w*|allerg\w*|diabet\w*|ill\w*|health\w*|medical|bab\w*|child\w*|"
    r"vegan|vegetarian|halal|pescatarian|dairy|gluten|protein|calor\w*|nutrition\w*|"
    r"leftover\w*|stored?|fridge|freezer|expired|unsafe|safe\w*|danger\w*|"
    r"receipt\w*|price\w*|cost|translat\w*|edit|swap|adapt|replace|increase|"
    r"switch|substitut\w*|delete|remove|omit|order|cancel|share|set|update)\b"
)
_WRITE = re.compile(
    r"^(?!.*\b(?:did|have) (?:i|we)\b).*\b(?:add|put|write|check off|buy me)\b"
)
_CUES = {
    "ingredients": r"ingredients?|foods?|products?",
    "method": r"method|steps|instructions|directions|process|prepar\w*|"
              r"(?:make|cook|assemble) (?:it|that|the|this)|making|put together",
    "missing": r"missing|left to|buy|shop for|need .+ groceries|purchase|lack|pick up|short of",
    "available": r"on hand|available|handy|in stock|got|have|own|at home|kitchen",
    "listed": r"shopping list|grocery list|listed|on (?:our|my|the) list|list to buy",
    "preferences": r"preferences|filters?|diet|settings",
}
_CUES = {tag: re.compile(r"\b(?:" + exp + r")\b") for tag, exp in _CUES.items()}


def words(question):
    return set(re.findall("[a-z]+", question.lower()))


def allowed_words(rows):
    return sorted({word for row in rows if row["label"] != "other"
                   for word in words(row["question"])})


def proposal(question, probabilities, allowed=None):
    p = np.asarray(probabilities, dtype=np.float64)
    if (p.shape != (len(LABELS),) or not np.isfinite(p).all() or
            (p < 0).any() or not np.isclose(p.sum(), 1.0)):
        raise ValueError("Invalid action distribution")
    if not isinstance(question, str) or not 6 <= len(question) <= 130:
        return "other"
    q = question.lower().replace("’", "'")
    guess = LABELS[int(p.argmax())]
    if (guess == "other" or p.max() <= 0.8 or
            not re.fullmatch("[a-z ,'-]+[?.!]*", q) or
            _VETO.search(q) or _WRITE.search(q) or
            not _CUES[guess].search(q) or
            (allowed is not None and not words(q).issubset(allowed))):
        return "other"
    return guess


def fit(rows, vectors=None):
    qs = [r["question"] for r in rows]
    ys = [r["label"] for r in rows]
    groups = {}
    for row in rows:
        if groups.setdefault(row["core"], row["fold"]) != row["fold"]:
            raise ValueError("Overlapping frames")
    if len(set(qs)) != len(qs) or len(set(groups.values())) < 2:
        raise ValueError("Distinct examples and folds required")
    if vectors is not None and (vectors.shape != (len(qs), 384) or
                                not np.isfinite(vectors).all()):
        raise ValueError("Invalid semantic features")

    def train(keep):
        vocab = [] if vectors is not None else vocabulary(qs[i] for i in keep)
        x = vectors if vectors is not None else encode(qs, vocab)
        return fit_balanced(x[keep], [ys[i] for i in keep], LABELS), vocab, x

    held = np.zeros((len(rows), len(LABELS)))
    for fold in sorted(set(groups.values())):
        keep = [i for i, row in enumerate(rows) if row["fold"] != fold]
        test = [i for i, row in enumerate(rows) if row["fold"] == fold]
        head, _, x = train(keep)
        held[test] = scores(x[test], *head, LABELS)
    head, vocab, _ = train(list(range(len(rows))))
    return head, vocab, held
