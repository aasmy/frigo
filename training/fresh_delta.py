"""Check whether a pair became sensitive to a changed kitchen fact."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path
from types import SimpleNamespace

from experiment import digest, read, write
from fresh_review import clean, score, verify


def verified(args, paths):
    course, run, directory = paths
    report = read(directory/'report.json')
    if (digest(directory/'answers.json') != report['answers']
            or report['manifest'] != args.signature or report['course'] != digest(course/'manifest.json')
            or report['run'] != digest(run/'hashes.json')
            or any(Path(k).name != k or digest(Path(__file__).with_name(k)) != v
                   for k, v in report['code'].items())):
        raise ValueError('Changed generation evidence')
    rows, familiar = verify(SimpleNamespace(**vars(args), run=run, course=course))
    outputs = read(directory/'answers.json')
    if score(rows, outputs, familiar) != report['result']:
        raise ValueError('Changed scoring')
    return rows, outputs, familiar


def changes(rows, previous, current):
    pairs = defaultdict(dict)
    for r, before, after in zip(rows, previous, current, strict=True):
        key = r['lang'], r['topic'], r['pair']
        if r['side'] in pairs[key]:
            raise ValueError('Repeated pair member')
        pairs[key][r['side']] = tuple(clean(x) for x in (before['reply'], after['reply'], r['answer']))
    totals = defaultdict(Counter)
    for (lang, topic, _), pair in pairs.items():
        if set(pair) != {0, 1} or pair[0][2] == pair[1][2]:
            raise ValueError('Expected distinct alternatives')
        a, b = pair[0], pair[1]
        status = ('same' if a[0] == b[0] else 'different')+'_to_'+(
            'same' if a[1] == b[1] else 'different')
        for group in ('all', lang, topic, lang+'-'+topic):
            counts = totals[group]
            counts['pairs'] += 1
            counts[status] += 1
            counts['unchanged_replies'] += sum(r[0] == r[1] for r in (a, b))
    return dict(totals)


def compare(args):
    if args.output.exists() or args.previous[1] == args.current[1]:
        raise ValueError('Choose different runs and a new report')
    rows, left, familiar_a = verified(args, args.previous)
    other, right, familiar_b = verified(args, args.current)
    if rows != other:
        raise ValueError('Different prompts')
    delta = changes(rows, left, right)
    common = set(range(len(rows)))-set(familiar_a)-set(familiar_b)
    results = []
    for path, outputs, seen in [(args.previous, left, familiar_a), (args.current, right, familiar_b)]:
        stats = score(rows, outputs, seen)
        stats['new_to_both'] = score(rows, outputs, set(range(len(rows)))-common)['unfamiliar']
        print(stats['all'], stats['new_to_both'])
        results.append(dict(source=digest(path[2]/'report.json'), scores=stats))
    write(args.output, dict(panel=args.signature, trials=results, changes=delta, code=digest(Path(__file__))))
    print(delta['all'], digest(args.output))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('source', 'panel', 'vocab', 'output'):
        parser.add_argument(name, type=Path)
    for name in ('--previous', '--current'):
        parser.add_argument(name, type=Path, nargs=3, required=True)
    parser.add_argument('--signature', required=True)
    compare(parser.parse_args())
