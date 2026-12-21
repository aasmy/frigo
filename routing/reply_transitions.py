"""Audit paired controller transcripts with conversation boundaries intact."""

from dataclasses import dataclass

from routing.recipe_audit import Turn


@dataclass(frozen=True)
class Changes:
    direct: tuple[int, ...]
    downstream: tuple[int, ...]
    displaced: tuple[int, ...]


def _check(row):
    if (row["local"] is not True or row["quota"] != 0
            or row["error"] or row["thinking"] or row["blocked"]
            or not row["reply"].strip()):
        raise ValueError("Expected a completed, unmetered offline reply")
    if not row["id"] or not row["question"].strip():
        raise ValueError("Missing conversation ID or question")


def compare(original, trial):
    """Index every changed turn. A later turn may have different input history.

    Displacement is a structural alarm, not a check of semantic correctness.
    Review all new methods and downstream replies against the user request.
    """
    if not original or len(original) != len(trial):
        raise ValueError("Expected two complete transcripts")
    direct, downstream, displaced = [], [], []
    seen = set()
    previous = None
    for index, (left, right) in enumerate(zip(original, trial)):
        _check(left)
        _check(right)
        for field in ("id", "question", "group", "expected"):
            if left[field] != right[field]:
                raise ValueError(f"Misaligned {field} at turn {index}")
        if left["id"] != previous:
            previous = left["id"]
            if previous in seen:
                raise ValueError("Split conversation")
            seen.add(previous)
            changed = False
        if left == right:
            continue
        if changed:
            downstream.append(index)
            continue
        changed = True
        direct.append(index)
        before = Turn.from_reply(None, left)
        after = Turn.from_reply(None, right)
        if (not before.can_suggest or left["pendingIngredients"] is not None
                or left["activeRecipe"] or not after.selected
                or right["activeRecipe"] != after.selected
                or right["rephrase"] or right["generic"]):
            displaced.append(index)
    return Changes(tuple(direct), tuple(downstream), tuple(displaced))
