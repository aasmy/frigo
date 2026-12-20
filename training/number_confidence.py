"""Estimate the cost of withholding uncertain numeric copies. Offline only."""
import argparse
from collections import Counter, defaultdict
import math
from pathlib import Path

from tokenizers import Tokenizer
import torch

from answer_fields import fold, numbers
from experiment import digest, read, write
from focused_fit import Guard
from market_fit import encode, split, verify
from market_reader import batches
from market_review import regression, restore
from stress_review import check


def margin(scores, names):
    """Compare the selected span to the strongest different normalized answer."""
    if len(names) != len(scores) or not names or not all(map(math.isfinite, scores)):
        raise ValueError('Invalid ranking')
    top = max(range(len(scores)), key=scores.__getitem__)
    selected = names[top]
    key = fold(selected)
    other = [s for s, text in zip(scores, names, strict=True) if fold(text) != key]
    return selected, scores[top]-max(other) if other else 0.


@torch.inference_mode()
def ranks(head, data):
    head.eval()
    values = []
    for group, inputs in batches(data, list(range(len(data))), 64):
        scores = head(*inputs).tolist()
        for i, row in zip(group, scores, strict=True):
            names = data[i][1]
            values.append(margin(row[:len(names)], names))
    return values


def absent(row):
    return row.get('missing', row['topic'] == 'weight' and row['side'] == 1)


def calibrate(rows, values):
    # Reject ties. The first accepted margin must exceed every numeric
    # mistake on absent measurements in development.
    errors = [gap for row, (text, gap) in zip(rows, values, strict=True)
              if absent(row) and numbers(text)]
    if not errors:
        raise ValueError('No development errors for calibration')
    return max(errors)


def assess(rows, values, cutoff):
    counts = defaultdict(Counter)
    for row, (text, gap) in zip(rows, values, strict=True):
        numeric = bool(numbers(text))
        keep = not numeric or gap > cutoff
        right = fold(text) == fold(row['answer'])
        for k in ('all', row['lang']):
            c = counts[k]
            c['rows'] += 1
            c['retained'] += keep
            c['correct_kept'] += keep and right
            c['numeric'] += numeric
            c['numeric_kept'] += numeric and keep
            c['wrong_numbers_kept'] += numeric and keep and not right
            c['correct_numbers_lost'] += numeric and right and not keep
            if absent(row):
                c['missing'] += 1
                c['digits_before'] += numeric
                c['digits_after'] += numeric and keep
            elif row['topic'] == 'weight':
                c['visible'] += 1
                c['visible_correct_before'] += right
                c['visible_correct_after'] += right and keep
    return dict(counts)


def run(args):
    if args.output.exists():
        raise ValueError('Use a new report')
    torch.set_num_threads(1)
    guard = Guard(args.output.parent)
    guard.wait()
    meta = verify(args)
    heads = restore(args.run, args.report, args.signature)
    tok = Tokenizer.from_file(str(args.vocab))
    dev = split(args.course, meta, 'development')
    features = encode(dev, tok, guard)
    thresholds = {}
    groups = {'development': {}}
    for key, head in heads.items():
        values = ranks(head, features)
        if [text for text, _ in values] != read(args.run/f'dev-{key}.json'):
            raise ValueError('Changed development predictions')
        cutoff = calibrate(dev, values)
        thresholds[key] = cutoff
        groups['development'][key] = dict(values=values, stats=assess(dev, values, cutoff))
    print('thresholds', thresholds)
    panels = dict(regression(args.earlier, read(args.audit)))
    panels['test'] = split(args.course, meta, 'test')
    panels['stress'] = check(args.source, args.panel, args.seal, args.vocab)
    for name, rows in panels.items():
        groups[name] = {}
        data = encode(rows, tok, guard)
        for key, head in heads.items():
            values = ranks(head, data)
            stats = assess(rows, values, thresholds[key])
            groups[name][key] = dict(values=values, stats=stats)
            print(name, key, stats['all'])
    write(args.output, dict(report=args.report, audit=args.signature, seal=args.seal,
                            thresholds=thresholds, results=groups,
                            code={f: digest(Path(__file__).with_name(f)) for f in
                                  ('number_confidence.py', 'market_review.py', 'stress_review.py')}))
    print(digest(args.output))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'vocab', 'audit', 'run', 'earlier', 'source', 'panel', 'output'):
        parser.add_argument(name, type=Path)
    for name in ('signature', 'report', 'seal'):
        parser.add_argument('--'+name, required=True)
    run(parser.parse_args())
