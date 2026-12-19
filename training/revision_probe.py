"""Compare paired generation with forced answer likelihood on the same cases."""
import argparse
from collections import defaultdict
from pathlib import Path

import torch

from experiment import digest, read, write
from focused_fit import Guard
from posttrain import encode_turn, loss_on
from preference_probe import candidate, measures
from revision_check import result


def verified(evidence, run):
    report = read(evidence/'report.json')
    for key in ('cases', 'answers'):
        if report[key] != digest(evidence/(key+'.json')):
            raise ValueError('Changed '+key)
    if report['run'] != digest(run/'hashes.json'):
        raise ValueError('Different candidate')
    rows, answers = [read(evidence/(name+'.json')) for name in ('cases', 'answers')]
    if report['results'] != result(rows, answers):
        raise ValueError('Generation report mismatch')
    return rows, report['results']


def compare(rows, generated, measure):
    pairs = defaultdict(list)
    for row in rows:
        pairs[row['lang']+'-'+row['topic'], row['kitchen']].append(row)
    items = []
    for (key, kitchen), group in pairs.items():
        if (len(group) != 2 or [r['side'] for r in group] != [0, 1]
                or group[0]['answer'] == group[1]['answer']):
            raise ValueError('Invalid alternative pair')
        loss = [[measure(dict(row, answer=choice['answer'])) for choice in group] for row in group]
        items.append(dict(group=key, kitchen=kitchen, losses=loss, **measures(*loss)))
    totals = {}
    if set(generated) != {key for key, _ in pairs}:
        raise ValueError('Changed groups')
    for key, report in generated.items():
        subset = [r for r in items if r['group'] == key]
        n = len(subset)
        if report['pairs'] != n:
            raise ValueError('Changed pair count')
        totals[key] = dict(pairs=n, preferred=sum(x['correct'] for x in subset),
                           both_preferred=sum(x['both'] for x in subset),
                           both_improved=sum(x['both_improved'] for x in subset),
                           mean_gain=sum(x['mean_gain'] for x in subset)/n,
                           both_generated=report['both_strict'], generated=report['strict'])
    return dict(pairs=items, totals=totals)


def probe(run, vocab, evidence, output):
    if output.exists():
        raise ValueError('Use a new report path')
    rows, generated = verified(evidence, run)
    guard = Guard(output.parent)
    guard.wait()
    model, tok = candidate(run, vocab)

    @torch.inference_mode()
    def measure(row):
        guard.wait()
        batch = [encode_turn(tok, row, True)]
        return loss_on(model, batch, 0, True, device='cpu').item()

    report = compare(rows, generated, measure)
    write(output, dict(report, evidence=digest(evidence/'report.json'), vocab=digest(vocab),
          code={name: digest(Path(__file__).with_name(name)) for name in
                ('revision_probe.py', 'revision_check.py', 'preference_probe.py', 'posttrain.py')}))
    print(report['totals'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('run', 'vocab', 'evidence', 'output'):
        parser.add_argument(name, type=Path)
    probe(**vars(parser.parse_args()))
