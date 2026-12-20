"""Offline comparisons only. No replies, labels or scores go to the app."""
from collections import Counter

from routing.dialogue import LABELS

RISKS = ("health", "allergen", "storage")


def specialist_target(label):
    if label not in LABELS:
        raise ValueError("Unknown topic")
    if label == "health":
        return "personal"
    return label if label in RISKS else "other"


def risk_label(label):
    if label not in LABELS:
        raise ValueError("Unknown topic")
    return label if label in RISKS else "other"


def compare(head, specialist, vectors, cases):
    """Evaluate with each branch's own history, never the reference topic."""
    ordinary = head.replay(vectors, cases)
    combined, single = [], []
    previous = last_case = None
    for vector, case in zip(vectors, cases, strict=True):
        if case != last_case:
            previous = None
        last_case = case
        alert = specialist.predict(vector)
        if alert not in (None, "personal", "allergen", "storage"):
            raise ValueError("Unexpected safety prediction")
        current = "health" if alert == "personal" else alert
        single.append(current or "other")
        topic = head.predict(vector, previous)
        if current and topic not in RISKS:
            topic = current
        combined.append(topic)
        previous = topic
    return {"baseline": ordinary, "independent": single, "combined": combined}


def score(cases, labels, predictions):
    """Keep a wrong kind of warning separate from a completely missed risk."""
    outcomes = Counter()
    matrix = Counter()
    seen, failed = set(), set()
    previous = None
    for case, truth, guess in zip(cases, labels, predictions, strict=True):
        if not case or (case != previous and case in seen):
            raise ValueError("Dialogues must be contiguous")
        previous = case
        seen.add(case)
        actual, result = risk_label(truth), risk_label(guess)
        matrix[actual, result] += 1
        if actual != result:
            failed.add(case)
        if actual == "other":
            outcomes["ordinary"] += 1
            outcomes["false_alerts"] += int(result != actual)
        else:
            outcomes["risks"] += 1
            outcomes["exact"] += int(actual == result)
            outcomes["misses"] += int(result == "other")
            outcomes["confused"] += int(result in RISKS and result != actual)
    if not seen:
        raise ValueError("Empty comparison")
    topics = (*RISKS, "other")
    return dict(outcomes, turns=len(labels), conversations=len(seen),
                complete=len(seen - failed), correct=sum(matrix[x, x] for x in topics),
                confusion={x: {y: matrix[x, y] for y in topics} for x in topics})
