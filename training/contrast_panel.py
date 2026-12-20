"""Audit minimal request changes and exclude familiar wording before scoring."""
import argparse
from collections import Counter
from pathlib import Path

from experiment import digest, read, write
from field_selector import verified, words
from reader_compare import overlap
from reader_panel import panel, seal


def distance(a, b):
    costs = list(range(len(b)+1))
    for i, x in enumerate(a, 1):
        prev, costs = costs, [i]
        for j, y in enumerate(b, 1):
            costs.append(min(costs[-1]+1, prev[j]+1, prev[j-1]+(x != y)))
    return costs[-1]


def examine(templates, original, excluded):
    if not templates or len(templates) % 2:
        raise ValueError('Incomplete pairs')
    cases = panel(templates, original)
    overlap(excluded, cases)
    distances = Counter()
    size = len(original[0])
    roles = {}
    for offset in range(0, len(templates), 2):
        positive, negative = templates[offset:offset+2]
        if (positive['action'] == 'decline' or negative['action'] != 'decline'
                or negative['name'] != positive['name']+'_blocked'):
            raise ValueError('Not a matched rejection')
        for i in range(offset*size, (offset+1)*size):
            q, other = cases[i], cases[i+size]
            a, b = (tuple(words(r['question'])) for r in (q, other))
            edits = distance(a, b)
            if not 1 <= edits <= 3 or q['index'] != other['index'] or other['target'] != 4:
                raise ValueError('Unmatched or excessive change')
            for text, allowed in ((a, True), (b, False)):
                if roles.setdefault(text, allowed) != allowed:
                    raise ValueError('Same input on both sides')
            distances[edits] += 1
    return dict(cases=len(cases), unique=len(roles), edit_counts=dict(distances),
                available=sum(c['target'] != 4 for c in cases))


def build(folder, audit, source, previous, wording, requests, out):
    excluded = [r['question'] for r in read(previous)]
    excluded.extend(read(wording))
    excluded.extend(read(requests))
    excluded.extend(r['messages'][1]['content'] for r in read(folder/'practice.json'))
    stats = examine(read(source), verified(folder, audit, 'reserved'), excluded)
    seal(folder, audit, source, out)
    evidence = dict(stats=stats, manifest=digest(out/'manifest.json'), code=digest(Path(__file__)),
                    previous=digest(previous), wording=digest(wording), requests=digest(requests))
    write(out/'contrast.json', evidence)
    print(stats, digest(out/'contrast.json'))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('folder', 'audit', 'source', 'previous', 'wording', 'requests', 'out'):
        parser.add_argument(name, type=Path)
    build(**vars(parser.parse_args()))
