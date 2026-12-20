"""Evaluate private single-turn routing against independently labeled app turns."""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
import re
import unicodedata

from routing.intent import IntentRouter
from routing.selector import LABELS
from routing.specialists import SpecialistRouter, TOPICS


# A topic match alone cannot substitute for completing a kitchen action.
# In particular the health label cannot distinguish an emergency.
FAMILY = {
    "stock": "pantry", "dates": "pantry", "shopping": "pantry",
    "label": "nutrition", "state": "nutrition", "batch": "nutrition",
    "storage": "health", "allergen": "health",
    "recipe": "meal", "cook": "meal",
}
KNOWN = set(LABELS) | {v for group in TOPICS.values() for v in group}


def read_turns(lines):
    """Read case|app result|expected route|question. Use new for a blind panel."""
    seen = set()
    failed = set()
    rows = []
    for number, line in enumerate(lines, 1):
        fields = [field.strip() for field in line.split("|")]
        if len(fields) != 4:
            raise ValueError(f"Invalid turn on line {number}")
        case, result, label, question = fields
        text = unicodedata.normalize("NFKC", question).casefold()
        key = tuple(re.findall(r"\w+", text))
        if (not case or not key or key in seen or len(question) > 1500
                or label not in {*FAMILY, "meal", "nutrition", "health", "other"}
                or result not in {"pass", "first", "later", "new"}
                or (result == "first" and case in failed)
                or (result == "later" and case not in failed)):
            raise ValueError(f"Invalid or repeated turn on line {number}")
        if result == "first":
            failed.add(case)
        seen.add(key)
        rows.append((result, label, question))
    if not rows:
        raise ValueError("Empty panel")
    if len({result == "new" for result, _, _ in rows}) != 1:
        raise ValueError("Separate new questions from prior app results")
    return rows


def score(label, routes):
    if not routes or not set(routes) <= KNOWN:
        raise ValueError("Unknown route")
    groups = {FAMILY.get(r, r) for r in routes}
    exact = set(routes) == {label}
    if label == "meal":
        exact = set(routes) <= {"recipe", "cook"}
    return dict(exact=exact, family=groups == {FAMILY.get(label, label)})


def audit(rows, prior, candidate):
    counts = defaultdict(Counter)
    trace = []
    for number, (result, label, question) in enumerate(rows, 1):
        before, after = prior.route(question), candidate.route(question)
        a, b = score(label, before), score(label, after)
        keys = ["total", result, "target_" + label]
        if label in {"storage", "allergen", "health"}:
            keys.append("safety")
        for key in keys:
            counts[key].update(
                total=1, prior=a["exact"], candidate=b["exact"],
                prior_family=a["family"], candidate_family=b["family"],
                gained=b["exact"] and not a["exact"],
                lost=a["exact"] and not b["exact"],
            )
        trace.append(dict(line=number, prior=sorted(before), candidate=sorted(after)))
    return dict(counts=counts, routes=trace)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base", type=Path)
    parser.add_argument("heads", type=Path)
    parser.add_argument("panel", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    with args.panel.open(encoding="utf-8-sig") as stream:
        rows = read_turns(stream)
    paths = args.base / "base", args.base / "second-head.npz"
    prior = IntentRouter(*paths)
    candidate = SpecialistRouter(*paths, args.heads)
    report = audit(rows, prior, candidate)
    with args.output.open("x", encoding="utf-8") as stream:
        json.dump(report, stream, indent=2)
    print(json.dumps(report["counts"], sort_keys=True))


if __name__ == "__main__":
    main()
