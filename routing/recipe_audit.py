"""Compare offline suggestions to actual English app decisions by recipe ID."""

from dataclasses import dataclass


@dataclass(frozen=True)
class Turn:
    target: str | None
    selected: str | None
    can_suggest: bool

    @classmethod
    def from_reply(cls, target, reply):
        if not reply["local"] or reply["quota"] != 0:
            raise ValueError("Expected an unmetered local response")
        selected = reply["selected"] or None
        # Never replace a warning, amount request or non-recipe shortcut.
        eligible = bool(
            reply["rephrase"]
            and (reply["generic"] or reply["shortcut"] == "meal")
            and reply["shortcut"] in (None, "meal")
            and reply["grams"] is None
            and not selected
            and not any(reply[key] for key in (
                "safety", "storage", "pendingFood", "stock", "shopping",
                "doneness", "paused", "tip",
            ))
        )
        return cls(target, selected, eligible)


def compare(turns, predictions, *, fallback):
    """Count wrong suggestions separately from abstentions and from gains."""
    if not turns or len(predictions) != len(turns):
        raise ValueError("Expected aligned turns and predictions")
    exact = wrong = declined = negative = added = new_errors = 0
    for turn, proposed in zip(turns, predictions):
        if proposed is not None and (not isinstance(proposed, str) or not proposed.strip()):
            raise ValueError("Expected a recipe ID or None")
        pick = proposed
        if fallback and (turn.selected or not turn.can_suggest):
            pick = turn.selected
        if pick is None:
            if turn.target is None:
                negative += 1
            else:
                declined += 1
        elif pick == turn.target:
            exact += 1
            added += turn.selected != pick
        else:
            wrong += 1
            new_errors += turn.selected != pick
    return dict(exact=exact, wrong=wrong, declined=declined,
                withheld=negative, added=added, new_errors=new_errors)
