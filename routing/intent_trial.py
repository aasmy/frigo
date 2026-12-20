"""Offline comparison of constrained English kitchen decisions."""
from collections import Counter
import string

import numpy as np

from routing.dialogue import LABELS
from routing.recovery import DESTINATIONS, target


KEYS = tuple(string.ascii_uppercase[:len(LABELS)])
_INSTRUCTION = (
    "Classify the user's main kitchen request. Reply with exactly one letter. "
    "A meal idea, cooking, recipe or technique. B food composition, calories or weighing. "
    "C groceries already owned, saved quantity or location. D grocery shopping or list. "
    "E recorded dates or upcoming expiry. F spoilage, storage, handling or food safety. "
    "G allergies or cross-contact. H personal health, medication or diet targets. "
    "I other tasks including external actions, ordering, payments or messaging. "
    "Give safety or personal concerns priority over food names."
)


def messages(question):
    if (not isinstance(question, str) or not question.strip() or len(question) > 500
            or "<|" in question or "|>" in question):
        raise ValueError("Expected plain question text")
    return [{"role": "system", "content": _INSTRUCTION},
            {"role": "user", "content": question}]


def distribution(logits):
    values = np.asarray(logits, dtype=np.float64)
    if values.shape != (len(LABELS),) or not np.isfinite(values).all():
        raise ValueError("Expected finite topic logits")
    probabilities = np.exp(values - values.max())
    return probabilities / probabilities.sum()


def suggestion(logits, comparison, *, unanswered):
    if unanswered is not True:
        return None
    scores = distribution(logits)
    other = np.asarray(comparison, dtype=np.float64)
    if (other.shape != scores.shape or not np.isfinite(other).all()
            or (other < 0).any() or (other > 1).any() or not np.isclose(other.sum(), 1)):
        raise ValueError("Expected a topic distribution")
    best = scores.argmax()
    name = LABELS[best]
    if best != other.argmax() or name not in DESTINATIONS:
        return None
    for row in (scores, other):
        reject = sum(p for label, p in zip(LABELS, row) if label not in DESTINATIONS)
        if row[best] < 0.80 or reject >= 0.10:
            return None
    return name


def results(expected, predicted):
    if not len(expected) or len(expected) != len(predicted):
        raise ValueError("Expected one choice per question")
    pairs = Counter(zip(expected, predicted))
    groups = Counter()
    for (correct, actual), count in pairs.items():
        groups[target(correct), target(actual)] += count
    return {
        "count": len(expected),
        "topics": sum(n for (a, b), n in pairs.items() if a == b),
        "groups": sum(n for (a, b), n in groups.items() if a == b),
        "false_offers": sum(n for (a, b), n in groups.items() if a == "reject" and b != a),
        "confusions": {f"{a}>{b}": n for (a, b), n in sorted(pairs.items()) if a != b},
    }


def offer_results(expected, offers, unanswered):
    """Separate hypothetical coverage from offers on actual fallback turns."""
    if not len(expected) or not len(expected) == len(offers) == len(unanswered):
        raise ValueError("Expected aligned fallback decisions")
    totals = dict(eligible=0, rejected=0, offered=0, correct=0, unsafe=0)
    actual = totals.copy()
    for label, choice, generic in zip(expected, offers, unanswered):
        if (choice is not None and choice not in DESTINATIONS) or type(generic) is not bool:
            raise ValueError("Invalid offer or fallback flag")
        reject = target(label) == "reject"
        for stats in ([totals, actual] if generic else [totals]):
            stats["rejected" if reject else "eligible"] += 1
            if choice is not None:
                stats["offered"] += 1
                stats["correct"] += int(label == choice)
                stats["unsafe"] += int(reject)
    return {"all": totals, "fallback": actual}


def select_epoch(records):
    if not records or records[0]["epoch"] != 0:
        raise ValueError("The unadapted reference is required")
    limit = records[0]["dev"]["false_offers"]
    return max((row for row in records if row["dev"]["false_offers"] <= limit),
               key=lambda row: (row["dev"]["groups"], row["dev"]["topics"],
                                -row["drift"]))["epoch"]
