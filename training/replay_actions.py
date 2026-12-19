"""Audit a frozen run before and after independent evidence checks."""
import argparse
from collections import Counter
from pathlib import Path
import shutil

from experiment import digest, read, write
from lessons import ACTIONS, ROOT
from review import check_files
from select_action import THRESHOLD, assess, course, report


def replay(cards, rows, original):
    revised = []
    for row, old in zip(rows, original, strict=True):
        card = cards[row['food'], row['lang']]
        new = assess(row, card, old['scores'])
        for field in ('action', 'lang', 'predicted', 'match', 'guarded', 'followup'):
            if new[field] != old[field]:
                raise ValueError('Prediction mismatch at '+field)
        if new['eligible'] != old['accepted'] or (new['accepted'] and new['reply'] != old['reply']):
            raise ValueError('Changed baseline')
        revised.append(new)
    return revised, dict(before=report(original), after=report(revised),
                         vetoes=dict(Counter(r['veto'] for r in revised if r['veto'])),
                         guarded=sum(r['guarded'] for r in revised))


def audit(path, run, output):
    cards = course(path)
    check_files(run)
    settings = read(run/'settings.json')
    snapshot = digest(path/'manifest.json')
    if (settings['course'] != snapshot or tuple(settings['actions']) != ACTIONS
            or settings['threshold'] != THRESHOLD):
        raise ValueError('Mismatched evidence or settings')
    output.mkdir(exist_ok=False, parents=True)
    for name in ('replay_actions.py', 'select_action.py', 'portion_evidence.py', 'response_checks.py'):
        shutil.copyfile(ROOT/name, output/name)
    write(output/'sources.json', dict(course=snapshot, run=digest(run/'hashes.json')))
    results = {}
    for split in ('test', 'fresh', 'reject', 'guard'):
        rows = read(path/(split+'.json'))
        old = read(run/('replies.json' if split == 'test' else split+'.json'))
        revised, results[split] = replay(cards, rows, old)
        write(output/(split+'.json'), revised)
        print(split, results[split])
    write(output/'result.json', results)
    write(output/'hashes.json', {p.name: digest(p) for p in sorted(output.iterdir())})
    check_files(output)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for field in ('course', 'run', 'output'):
        parser.add_argument(field, type=Path)
    args = parser.parse_args()
    audit(args.course, args.run, args.output)
