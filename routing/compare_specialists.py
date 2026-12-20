"""Compare two local classifiers on the same labeled English questions."""
import argparse
import json
from pathlib import Path

from routing.selector import Encoder
from routing.specialists import Specialist, TOPICS


def read_panel(lines):
    rows = []
    seen = set()
    labels = {label for group in TOPICS.values() for label in group} | {"other"}
    for number, line in enumerate(lines, 1):
        label, _, question = line.strip().partition("|")
        key = " ".join(question.casefold().split())
        if label not in labels or not key or key in seen:
            raise ValueError(f"Invalid or repeated question on line {number}")
        seen.add(key)
        rows.append((label, question))
    if not rows:
        raise ValueError("Empty panel")
    return rows


def compare(topic, prior, candidate, labels, vectors):
    counts = {name: dict(total=0, prior=0, candidate=0, gained=0, lost=0)
              for name in (*TOPICS[topic], "other")}
    for label, vector in zip(labels, vectors, strict=True):
        expected = label if label in TOPICS[topic] else None
        row = counts[expected or "other"]
        before = prior.predict(vector) == expected
        after = candidate.predict(vector) == expected
        row["total"] += 1
        row["prior"] += before
        row["candidate"] += after
        row["gained"] += after and not before
        row["lost"] += before and not after
    return counts


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("topic", choices=TOPICS)
    parser.add_argument("encoder", type=Path)
    parser.add_argument("prior", type=Path)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("panel", type=Path, help="One label|question per line")
    args = parser.parse_args()
    with args.panel.open(encoding="utf-8-sig") as stream:
        labels, questions = zip(*read_panel(stream))
    prior = Specialist(args.topic, args.prior)
    candidate = Specialist(args.topic, args.candidate)
    vectors = Encoder(args.encoder)(questions)
    print(json.dumps(compare(args.topic, prior, candidate, labels, vectors), indent=2))


if __name__ == "__main__":
    main()
