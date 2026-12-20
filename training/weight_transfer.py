"""Lock a new weight-only panel to an existing evidence rule before scoring."""
import argparse
from pathlib import Path

from experiment import digest, read, write
from market_check import exclude, user_turns
from market_fit import split, verify
from stress_review import check
from weight_review import assess


def run(args):
    if args.output.exists() or digest(args.prior) != args.reference:
        raise ValueError('Verify the earlier report and use a new output file')
    meta = verify(args)
    prior = read(args.prior)
    if (prior['audit'] != args.signature or
            any(digest(Path(__file__).with_name(n)) != h for n, h in prior['code'].items())):
        raise ValueError('Different evidence method')
    rows = check(args.source, args.panel, args.seal, args.vocab)
    blocked, signatures = exclude(args.earlier)
    if signatures != read(args.audit)['inputs']:
        raise ValueError('Earlier courses changed')
    stress = args.earlier/'stress29'
    if (digest(stress/'manifest.json') != prior['seal']
            or digest(stress/'cases.json') != read(stress/'manifest.json')['cases']):
        raise ValueError('Different stress cases')
    blocked.update(t for r in read(stress/'cases.json') for t in user_turns(r))
    for section in meta['splits']:
        blocked.update(t for r in split(args.course, meta, section) for t in user_turns(r))
    if any(row['topic'] != 'weight' or blocked.intersection(user_turns(row)) for row in rows):
        raise ValueError('Unexpected or repeated request')
    result = assess(rows)
    write(args.output, dict(reference=args.reference, seal=args.seal, code=digest(Path(__file__)),
                            **result))
    print(result['stats'], digest(args.output))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'vocab', 'audit', 'earlier', 'prior', 'source', 'panel', 'output'):
        parser.add_argument(name, type=Path)
    for name in ('signature', 'reference', 'seal'):
        parser.add_argument('--'+name, required=True)
    run(parser.parse_args())
