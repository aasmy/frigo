"""Offline contrast experiment. Short fragments can veto but never authorize a topic."""
import re

from routing.compact import LABELS, offer, terms
from routing.recovery import DESTINATIONS

_BOUNDARY = re.compile(
    r"(?<!\d)[.!?;,:]+|[.!?;,:]+(?!\d)|\b(?:but|however|instead|except|although)\b",
    re.IGNORECASE,
)
_WORDS = re.compile(r"[a-z]+|[0-9]+", re.IGNORECASE)
_DECLINE = [i for i, label in enumerate(LABELS) if label not in DESTINATIONS]


def clauses(question):
    """Preserve decimals, times, mixed units and words containing connectors."""
    terms(question, "words")
    parts = [p.strip() for p in _BOUNDARY.split(question) if p.strip()]
    if len(parts) < 2:
        return []
    return [p for p in parts if len(_WORDS.findall(p)) >= 3]


def cautious_offer(question, words, spans, *, unanswered):
    if unanswered is not True:
        return None
    label = offer(words.scores(question), spans.scores(question), unanswered=True)
    if label is None:
        return None
    for part in clauses(question):
        for head in (words, spans):
            scores = head.scores(part)
            if sum(scores[i] for i in _DECLINE) >= 0.25:
                return None
    return label
