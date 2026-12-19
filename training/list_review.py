"""Evaluate list grounding and report off-list or already-owned lines."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path
import time

from boundaries import normalize
from experiment import digest, read, write
from preference_probe import candidate
from repetition import inspect


def classify(row, reply):
    if not reply['ended'] or not reply['reply'].strip():
        return 'incomplete'
    text = normalize(reply['reply'])
    if text == normalize(row['answer']):
        return 'match'
    if text in ('nothing', 'ولا شي'):
        return 'missed'
    owned = {normalize(x[2:]) for x in row['messages'][1]['content'].splitlines() if x.startswith('- ')}
    if text in owned:
        return 'already_owned'
    return 'other'


def report(rows, replies):
    counts = defaultdict(Counter)
    pairs = defaultdict(dict)
    for row, answer in zip(rows, replies, strict=True):
        flags = inspect(row, answer)
        lang = row['lang']
        key = row['ref'], row['missing']
        if lang in pairs[key]:
            raise ValueError('Duplicate list case')
        outcome = classify(row, answer)
        pairs[key][lang] = outcome == 'match'
        group = counts[lang+('-complete' if row['missing'] is None else '-missing')]
        group[outcome] += 1
        group['total'] += 1
        group['loop'] += 'loop' in flags
        group['strict'] += answer['ended'] and answer['reply'].strip() == row['answer']
    if not pairs or any(set(x) != {'ar', 'en'} for x in pairs.values()):
        raise ValueError('Missing translations')
    return dict(groups=dict(counts), pairs=len(pairs), both=sum(all(x.values()) for x in pairs.values()))


def run(source, run_folder, vocab, out):
    from incremental import reply
    from posttrain import atomic, grade

    meta = read(source/'manifest.json')
    if meta['vocabulary'] != digest(vocab) or meta['purpose'] != 'evaluation only':
        raise ValueError('Unexpected test source')
    for name, sha in meta['files'].items():
        if Path(name).name != name or digest(source/name) != sha:
            raise ValueError('Changed source')
    rows = read(source/'checks.json')
    if len(rows) != meta['count']:
        raise ValueError('Incomplete input')
    model, tok = candidate(run_folder, vocab)
    out.mkdir(exist_ok=False, parents=True)
    outputs = []
    started = time.perf_counter()
    for row in rows:
        outputs.append(grade(row, *reply(model, tok, row['messages'])))
        if len(outputs) % 10 == 0:
            atomic(out/'replies.json', outputs)
            print(len(outputs), 'of', len(rows))
    elapsed = time.perf_counter()-started
    write(out/'replies.json', outputs)
    metrics = report(rows, outputs)
    write(out/'report.json', dict(source=digest(source/'manifest.json'), run=digest(run_folder/'hashes.json'),
        replies=digest(out/'replies.json'), seconds=elapsed, metrics=metrics,
        files={name: digest(Path(__file__).with_name(name)) for name in
               ('list_review.py', 'incremental.py', 'preference_probe.py', 'repetition.py', 'boundaries.py')}))
    print(metrics)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('source', 'run_folder', 'vocab', 'out'):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    run(args.source, args.run_folder, args.vocab, args.out)
