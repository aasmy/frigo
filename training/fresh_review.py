"""Use frozen private conversations for separate, candidate-specific audits."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path

from answer_fields import fold, numbers
from experiment import digest, read, write
from focused_fit import Guard
from incremental import reply
from posttrain import atomic, grade, load_course
from preference_probe import candidate
from repetition import inspect
from seal_turns import conversations, exclude


def clean(text):
    return fold(text).rstrip('.,،!?؟').strip()


def score(rows, outputs, familiar):
    totals = defaultdict(Counter)
    pairs = defaultdict(dict)
    for index, (row, out) in enumerate(zip(rows, outputs, strict=True)):
        text = clean(out['reply'])
        match = out['ended'] is True and text == clean(row['answer'])
        if not out['budget'] == 128 or type(out['ended']) is not bool:
            raise ValueError('Invalid stop flag or changed budget')
        flags = inspect(row, out)
        group = row['lang']+'-'+row['topic']
        for key in ('all', group, 'familiar' if index in familiar else 'unfamiliar'):
            count = totals[key]
            count.update(flags)
            count['rows'] += 1
            count['strict'] += match
            if row['missing']:
                count['missing'] += 1
                count['missing_strict'] += match
                count['digits_if_missing'] += bool(numbers(text))
        pair = pairs[group, row['pair']]
        if row['side'] in pair:
            raise ValueError('Duplicate side')
        pair[row['side']] = (text, match)
    for (group, _), entry in pairs.items():
        if set(entry) != {0, 1}:
            raise ValueError('Missing alternative')
        a, b = entry[0], entry[1]
        for key in ('all', group):
            totals[key]['pairs'] += 1
            totals[key]['both'] += a[1] and b[1]
            totals[key]['identical'] += a[0] == b[0]
    return dict(totals)


def verify(args):
    manifest = args.panel/'manifest.json'
    if digest(manifest) != args.signature:
        raise ValueError('Changed evaluation manifest')
    info = read(manifest)
    if (info['purpose'] != 'evaluation only' or digest(args.source) != info['source']
            or digest(args.vocab) != info['vocabulary']
            or digest(args.panel/'cases.json') != info['cases']
            or any(Path(name).name != name or digest(Path(__file__).with_name(name)) != sha
                   for name, sha in info['code'].items())):
        raise ValueError('Changed panel or implementation')
    rows = conversations(args.source.read_text(encoding='utf-8-sig').splitlines())
    if rows != read(args.panel/'cases.json'):
        raise ValueError('Could not rebuild conversations')
    course = digest(args.course/'manifest.json')
    if (course not in info['courses'] or read(args.run/'settings.json')['course'] != course
            or not read(args.run/'metrics.json').get('improved', True)):
        raise ValueError('Wrong course or no selected weights')
    data, _ = load_course(args.course)
    exclude(rows, [r for split in data.values() for r in split])
    labels = {fold(r['answer']) for r in data['train']}
    familiar = [i for i, r in enumerate(rows) if fold(r['answer']) in labels]
    if familiar != info['familiar'][course]:
        raise ValueError('Changed exposure')
    return rows, familiar


def run(args):
    out = args.output
    if out.exists():
        raise ValueError('Use a new output directory')
    rows, familiar = verify(args)
    guard = Guard(out)
    guard.wait()
    model, tok = candidate(args.run, args.vocab)
    out.mkdir(parents=True, exist_ok=False)
    outputs = []
    for row in rows:
        guard.wait()
        outputs.append(grade(row, *reply(model, tok, row['messages'])))
        if len(outputs) % 8 == 0:
            atomic(out/'answers.json', outputs)
            print(len(outputs))
    atomic(out/'answers.json', outputs)
    result = score(rows, outputs, familiar)
    write(out/'report.json', dict(manifest=args.signature, run=digest(args.run/'hashes.json'),
          course=digest(args.course/'manifest.json'), answers=digest(out/'answers.json'),
          code={n: digest(Path(__file__).with_name(n)) for n in
                ('fresh_review.py', 'incremental.py', 'repetition.py', 'preference_probe.py')},
          result=result))
    print(result)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('source', 'panel', 'course', 'run', 'vocab', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--signature', required=True)
    run(parser.parse_args())
