"""Probe direct evidence on weight questions only, with explicit abstentions."""
import argparse
from collections import Counter, defaultdict
from dataclasses import asdict
from pathlib import Path

from answer_fields import fold
from experiment import digest, read, write
from market_fit import split, verify
from market_review import regression
from number_confidence import absent
from stress_review import check
from weight_evidence import resolve


def assess(rows):
    stats = defaultdict(Counter)
    values = []
    for i, row in enumerate(rows):
        if row['topic'] != 'weight':
            continue
        finding = resolve(row['messages'])
        values.append(dict(index=i, **asdict(finding)))
        for group in ('all', row['lang']):
            c = stats[group]
            c['total'] += 1
            if absent(row):
                c['missing'] += 1
                c['numbers_when_missing'] += finding.amount is not None
            else:
                c['visible'] += 1
                c['matched'] += finding.amount == fold(row['answer'])
                c['no_answer'] += finding.amount is None
                c['incorrect'] += finding.amount is not None and finding.amount != fold(row['answer'])
    return dict(stats=dict(stats), evidence=values)


def run(args):
    if args.output.exists():
        raise ValueError('Use a new report')
    meta = verify(args)
    panels = dict(regression(args.earlier, read(args.audit)))
    panels['stress'] = check(args.source, args.panel, args.seal, args.vocab)
    for k in ('development', 'test'):
        panels[k] = split(args.course, meta, k)
    results = {}
    for name, rows in panels.items():
        result = assess(rows)
        results[name] = result
        print(name, result['stats']['all'])
    write(args.output, dict(audit=args.signature, seal=args.seal, results=results,
                            code={f: digest(Path(__file__).with_name(f)) for f in
                                  ('weight_evidence.py', 'weight_review.py', 'market_fit.py',
                                   'market_review.py', 'stress_review.py', 'number_confidence.py')}))
    print(digest(args.output))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'vocab', 'audit', 'earlier', 'source', 'panel', 'output'):
        parser.add_argument(name, type=Path)
    for name in ('signature', 'seal'):
        parser.add_argument('--'+name, required=True)
    run(parser.parse_args())
