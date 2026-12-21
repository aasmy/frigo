"""Compare read-only continuations without silently dropping a new subject."""
import re

from routing.recipe_turn import ACTIONS, allowed_words, proposal, words


_GLUE = words("""
a about after again all along already also am an and another any are as at back
be before begin can check complete could current currently clearly dish did do
does doin everything every for from full give go good got had has have having
help here hey hi how i if in into is it its just know like look make meal me
my need now of on one or our please really recipe remaining remind repeat see
selected should show so some start still tell that the them there these they
this those through to try up us want we what when whether which whole will with
would you your
""")
_REJECT = re.compile(
    r"\b(?:instead|then|after|before (?:you|we|i) change|but|another|another's|"
    r"earlier|previous|except|extra|only|recipe for tomorrow|your (?:diet|food|"
    r"settings|shopping|kitchen|grocery|profile)|my (?:friend|family|child)|"
    r"same as|besides|elsewhere|alternate|substitute|skip|twice|half|"
    r"how (?:long|many|much)|in order of|why|when (?:did|have)|lowest|"
    r"available in (?:the |a )?store|(?:can|could|will|would) you (?:buy|purchase|pick up))\b"
)


def profiles(rows):
    # Learn allowed task terms from that action alone. Shared openings are
    # not permission to substitute a different object or person's settings.
    result = {}
    for tag in ACTIONS:
        group = [r for r in rows if r["label"] == tag]
        if not group:
            raise ValueError("Missing action")
        result[tag] = sorted(set(allowed_words(group)) | _GLUE)
    return result


def restrict(question, vote, vocabulary):
    if vote == "other":
        return vote
    if vote not in ACTIONS:
        raise ValueError("Unknown action")
    q = question.lower().replace("’", "'")
    if _REJECT.search(q) or not words(q).issubset(vocabulary[vote]):
        return "other"
    return vote


def variants(question, semantic, lexical, vocabulary):
    s = proposal(question, semantic)
    l = proposal(question, lexical)
    a = restrict(question, s, vocabulary)
    b = restrict(question, l, vocabulary)
    votes = {a, b} - {"other"}
    return {
        "semantic": s,
        "lexical": l,
        "checked": a,
        "either": next(iter(votes)) if len(votes) == 1 else "other",
        "both": a if a == b else "other",
    }
