"""Find the earliest greedy departure from a required short reply."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path
from statistics import median

import torch

from experiment import digest, read, write
from field_check import cases, verified
from field_probe import evidence
from focused_fit import Guard
from incremental import Prefix
from posttrain import encode_turn, load_course
from preference_probe import candidate
from revision_probe import verified as revision_evidence


def trace(prefix, prompt, target):
    if not prompt or len(target) < 2 or target[-1] != 1 or any(i < 5 for i in target[:-1]):
        raise ValueError('Expected the full answer with a stop token')
    part = prompt
    for i, expected in enumerate(target):
        scores = prefix.advance(part)[0, 0]
        if not torch.isfinite(scores).all():
            raise ValueError('Nonfinite scores')
        chosen = scores.argmax().item()
        if chosen != expected:
            rank = 1 + (scores > scores[expected]).sum().item()
            return dict(position=i, expected=expected, chosen=chosen, rank=rank,
                        gap=(scores[chosen]-scores[expected]).item(),
                        tied=bool(scores[chosen] == scores[expected]),
                        missed_stop=expected == 1, premature_stop=chosen == 1)
        part = [chosen]
    return None


def summarize(items):
    groups = defaultdict(list)
    for entry in items:
        groups[entry['group']].append(entry['departure'])
    result = {}
    for key, departures in groups.items():
        wrong = [x for x in departures if x is not None]
        first = [x for x in wrong if x['position'] == 0]
        result[key] = dict(total=len(departures), matched=len(departures)-len(wrong),
            first=len(first), later=len(wrong)-len(first),
            missed_stop=sum(x['missed_stop'] for x in wrong),
            premature_stop=sum(x['premature_stop'] for x in wrong),
            median_first_rank=median(x['rank'] for x in first) if first else None,
            common_first=Counter(x['chosen'] for x in first).most_common(3))
    return result


def evaluate(archive, course, run, vocab, cards, revisions, output):
    if output.exists():
        raise ValueError('Use a new output path')
    guard = Guard(output.parent)
    guard.wait()
    _, manifest = load_course(course)
    if manifest['vocabulary'] != digest(vocab):
        raise ValueError('Different vocabulary')
    foods = list(cases(verified(archive)))
    evidence(foods, cards, run, course)
    changes, _ = revision_evidence(revisions, run)
    model, tok = candidate(run, vocab)
    items = []
    for folder, rows in [(cards, foods), (revisions, changes)]:
        answers = read(folder/'answers.json')
        for index, (row, saved) in enumerate(zip(rows, answers, strict=True)):
            guard.wait()
            ids, labels = encode_turn(tok, row, True)
            start = labels.count(-100)
            event = trace(Prefix(model), ids[:start], labels[start:])
            if event is None and (not saved['ended'] or tok.decode(labels[start:-1]).strip() != saved['reply']):
                raise ValueError('Reply disagrees with a matched sequence')
            topic = row['topic']
            if topic == 'protein':
                topic += '-absent' if row['hidden'] else '-shown'
            items.append(dict(group=row['lang']+'-'+topic, index=index, departure=event))
    totals = summarize(items)
    write(output, dict(totals=totals, details=items, candidate=digest(run/'hashes.json'),
          course=digest(course/'manifest.json'), vocabulary=digest(vocab),
          evidence=[digest(f/'report.json') for f in (cards, revisions)],
          code={name: digest(Path(__file__).with_name(name)) for name in
          ('first_error.py', 'incremental.py', 'posttrain.py', 'decoder.py', 'revision_probe.py',
           'field_probe.py', 'field_check.py', 'revision_check.py', 'preference_probe.py')}))
    for key, value in totals.items():
        print(key, value)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('archive', 'course', 'run', 'vocab', 'cards', 'revisions', 'output'):
        parser.add_argument(name, type=Path)
    evaluate(**vars(parser.parse_args()))
