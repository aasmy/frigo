"""Abstain when a topic match leaves part of the question unexplained."""
from collections import Counter
import re

from routing.lesson_search import LABELS
from routing.lesson_verifier import _CHECKS, verify


_NEUTRAL = frozenset("""
a about actually again all am an and any are as at be because been before
beginner being bit both but by can could curious d did do does during each
even explain for frigo from get getting give go going got had has have having
he help here hey hi how i if in into is it its just kitchen know like m make
makes making me much my need of off on one or our please question re really
reason s same see should so some someone still such t tell than that the them
then there these they thing this those to too trying understood understand up
us use using ve very want was we what when where which while why will with
wonder wondering would you your
""".split())
_CONFLICT = re.compile(
    r"\b(?:instead of (?:fries|chips)|as opposed to|unlike|but not|except|"
    r"rather than|opposite|alternative|disappear\w*|fewer|less|too few|"
    r"won't (?:bubble|inflate|puff)|don't (?:bubble|inflate|puff)|"
    r"(?:what|how) (?:else|to use)|other uses?|leftover\w*|"
    r"exposed|edge|rim|outer|tooth\w*|juice from|mash\w*|"
    r"bubbles? (?:gone|missing|collapse\w*|vanish\w*))\b"
)


def roots(text):
    stems = set()
    for word in re.findall("[a-z]+", text.lower()):
        if word in _NEUTRAL:
            continue
        for suffix in ("ied", "ies", "ing", "ed", "es", "s"):
            if word.endswith(suffix) and len(word) >= len(suffix) + 3:
                word = word[:-len(suffix)]
                if suffix in ("ied", "ies"):
                    word += "y"
                break
        if len(word) > 4:
            word = word.rstrip("e")
        stems.add(word)
    return stems


def learn(rows):
    """Each distinct unaugmented positive question votes once."""
    by_label = {label: set() for label in LABELS[1:]}
    for row in rows:
        label = row["label"]
        if label == "other" or row["question"] != row["core"] + "?":
            continue
        if label not in by_label or not row["core"].strip():
            raise ValueError("Invalid topic or question")
        by_label[label].update(roots(row["core"]))
    if not all(by_label.values()):
        raise ValueError("Missing topic vocabulary")
    counts = Counter(w for words in by_label.values() for w in words)
    shared = {w for w, count in counts.items() if count >= 4}
    return {topic: sorted(terms | shared) for topic, terms in by_label.items()}


def coverage(question, topic, vocabulary):
    if topic not in _CHECKS or topic not in vocabulary:
        raise ValueError("Missing topic")
    text = question.lower().replace("’", "'")
    known = set(vocabulary[topic])
    # Match the rule spans only, not the words in between the cues.
    for pattern in _CHECKS[topic][0]:
        for match in pattern.finditer(text):
            terms = roots(match.group())
            if len(terms) <= 2:
                known.update(terms)
    return sorted(roots(text) - known)


def compare(question, semantic, lexical, vocabulary):
    options = verify(question, semantic, lexical)
    topic = options["either"]
    eligible = (topic != "other" and
                not _CONFLICT.search(question.lower().replace("’", "'")))
    extra = coverage(question, topic, vocabulary) if eligible else None
    options["strict"] = topic if eligible and not extra else "other"
    options["relaxed"] = topic if eligible and len(extra) <= 1 else "other"
    return options, extra
