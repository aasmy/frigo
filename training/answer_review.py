"""Audit recipe responses, including paired history changes."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path

from answer_fields import flags_for
from boundaries import normalize
from experiment import digest, read, write
from review import inspect_run


def grade_cases(rows, replies):
    pairs = defaultdict(list)
    by_task = defaultdict(Counter)
    for row, reply in zip(rows, replies, strict=True):
        if not row['topic'].startswith('card_'):
            continue
        if row['topic'] != reply['topic'] or row['lang'] != reply['lang']:
            raise ValueError('Different answer order')
        text = reply['reply'].strip()
        complete = reply['ended'] is True
        exact = complete and text == row['answer']
        task = by_task[row['topic']]
        task['count'] += 1
        task['complete'] += complete
        task['exact'] += exact
        task['whole_context_echo'] += row['messages'][0]['content'] in text
        flags = flags_for(row, text)
        task.update(flags)
        task['flagged'] += bool(flags)
        if row['topic'] == 'card_choice':
            pairs[row['lang'], row['ref'], row['pair']].append((row, normalize(text), exact))

    outcomes = Counter()
    for pair in pairs.values():
        if len(pair) != 2:
            raise ValueError('Incomplete choice pair')
        (left, first, a), (right, second, b) = pair
        x, y = left['messages'], right['messages']
        if (len(x) != 4 or len(y) != 4 or x[0] != y[0] or x[1] == y[1] or x[2:] != y[2:]
                or left['selected'] != right['other'] or right['selected'] != left['other']
                or left['selected'] == right['selected']):
            raise ValueError('Not a controlled history pair')
        if a and b:
            outcomes['both_exact'] += 1
        elif first == second:
            outcomes['same_reply'] += 1
        elif a or b:
            outcomes['one_exact'] += 1
        else:
            outcomes['neither_exact'] += 1
    return dict(tasks={k: dict(unexpected_numbers=0) | dict(v) for k, v in by_task.items()},
                pairs=len(pairs), outcomes=dict(outcomes))


def audit(course, run):
    meta = read(course/'manifest.json')
    if any(digest(course/(key+'.json')) != split['sha256'] for key, split in meta['splits'].items()):
        raise ValueError('Changed course')
    rows = read(course/'test.json')
    if not any(row['topic'] == 'card_choice' for row in rows):
        raise ValueError('An answer course is required')
    outputs = inspect_run(course, run)
    report = {}
    for phase in ('before', 'after'):
        replies = outputs[phase, 'test']
        report[phase] = {}
        for lang in ('ar', 'en'):
            report[phase][lang] = grade_cases(
                [row for row in rows if row['lang'] == lang],
                [reply for reply in replies if reply['lang'] == lang])
    return dict(course=digest(course/'manifest.json'), run=digest(run/'hashes.json'), metrics=report,
                evaluator={name: digest(Path(__file__).with_name(name)) for name in
                           ('answer_review.py', 'answer_fields.py', 'review.py', 'boundaries.py')})


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'run', 'output'):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    if args.output.exists():
        parser.error('Use a new report path')
    write(args.output, audit(args.course, args.run))
