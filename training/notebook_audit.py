"""Verify a complete, reproducible set of fictional shopping updates."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path

from boundaries import normalize
from experiment import digest, read, write
from notebook_course import UNKNOWN, check, generate
from pantry_course import FILE, cards

BATCH = 'c6861118620cfee8ce1c6ffa6fa69875c7b9656682c354a221133263e2f7e195'


def signature(rows):
    return hashlib.sha256(json.dumps(rows, sort_keys=True).encode()).hexdigest()


def reviewed(rows):
    return signature(rows) == BATCH


def distribution(rows):
    counts = Counter()
    answers = {}
    for row in rows:
        key = row['lang']+'-'+row['topic']
        output = row['answer']
        answers.setdefault(key, set()).add(output)
        counts[key] += 1
        if row['topic'] != 'recorded':
            inventory = row['messages'][0]['content'].splitlines()[-1].split(': ', 1)[1]
            counts[key+'-position-'+str(inventory.split(' / ').index(output))] += 1
        elif output in UNKNOWN:
            counts[key+'-missing'] += 1
        elif not output.isascii() or not output.isdigit() or not 12 <= int(output) <= 380:
            raise ValueError('Unexpected recorded weight')
    return dict(counts=dict(counts), distinct={k: len(v) for k, v in answers.items()})


def inspect(base, course):
    from instruction_check import audit
    from posttrain import load_course
    from revision_check import cases, verify

    prior, _ = load_course(base)
    data, info = load_course(course)
    if info['original'] != digest(base/'manifest.json'):
        raise ValueError('Different parent')
    for split in ('validation', 'test', 'blind'):
        name = split+'.json'
        if digest(base/name) != digest(course/name):
            raise ValueError('Changed held rows')
    for name, expected in info['files'].items():
        if Path(name).name != name or digest(course/name) != expected:
            raise ValueError('Changed build source')
    for name in (FILE, 'notebook_course.py', 'pantry_course.py', 'dialogues.py'):
        if digest(Path(__file__).with_name(name)) != info['files'][name]:
            raise ValueError('Different generator files')
    first = len(prior['train'])
    if data['train'][:first] != prior['train']:
        raise ValueError('Changed original examples')
    rows = data['train'][first:]
    if not reviewed(rows):
        raise ValueError('Unreviewed batch')
    new = list(generate(cards((course/FILE).read_text('utf-8-sig').splitlines())))
    if new != rows or check(rows) != 480:
        raise ValueError('Could not reproduce all examples')
    excluded = list(cases())
    verify(excluded, list(data.values()))
    blocked = {normalize(r['messages'][-1]['content']) for r in excluded}
    if any(normalize(r['messages'][-1]['content']) in blocked for r in rows):
        raise ValueError('Repeated evaluation question')
    parent = audit(base)
    screen = audit(course)
    if not parent['eligible'] or parent['routing_misses'] or screen['routing_misses']:
        raise ValueError('Check the source and sensitive requests')
    if screen['issues'] not in ({}, {'unexpected source': len(rows)}):
        raise ValueError('Other screening findings')
    return dict(batch=signature(rows), reproduced=len(rows), parent=parent['manifest'],
                manifest=screen['manifest'], distribution=distribution(rows),
                screen=screen, excluded=len(excluded), code=digest(Path(__file__)))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('base', 'course', 'out'):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    if args.out.exists():
        parser.error('Use a fresh output path')
    report = inspect(args.base, args.course)
    write(args.out, report)
    print(report['distribution'], report['screen']['issues'])
