"""Offline next-turn comparison with bounded, topic-only context."""
from collections import Counter

from routing.intent_trial import LABELS, messages, results
from routing.recovery import target


def turn_messages(question, prior):
    if prior not in LABELS:
        raise ValueError("Expected one known preceding topic")
    packet = messages(question)
    packet[0]["content"] += (
        " The previous topic was " + prior + ". Use it only to resolve a follow-up. "
        "A new request can change topic. A correction or weighing report after a "
        "nutrition question stays in nutrition. A shopping list check is shopping "
        "and a home inventory check is stock even when following a recipe."
    )
    return packet


def conversation_results(dialogues, predictions):
    """Score a set of complete conversations, keeping boundaries explicit."""
    if not dialogues or len(dialogues) != len(predictions):
        raise ValueError("Expected aligned dialogues")
    labels, choices = [], []
    slices = {k: Counter() for k in ("first", "continue", "switch")}
    complete = 0
    groups = 0
    for expected, actual in zip(dialogues, predictions):
        if not expected or len(expected) != len(actual):
            raise ValueError("Missing or extra turns")
        labels.extend(expected)
        choices.extend(actual)
        complete += int(list(expected) == list(actual))
        groups += int(all(target(a) == target(b) for a, b in zip(expected, actual)))
        for i, (a, b) in enumerate(zip(expected, actual)):
            part = slices["first" if i == 0 else "continue" if expected[i-1] == a else "switch"]
            part["count"] += 1
            part["correct"] += int(a == b)
            part["false_offers"] += int(target(a) == "reject" and target(b) != "reject")
    return dict(results(labels, choices), dialogues=len(dialogues), complete=complete,
                complete_groups=groups, slices={k: dict(v) for k, v in slices.items()})
