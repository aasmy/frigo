"""Construct short natural answers and clarification turns from audited records."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path
import random
from string import Formatter

from experiment import digest, read, write
from market_check import ReadBack
from market_course import PARTS, ROOT, phrases, vocabulary
from market_fit import split, verify

SEED = 924
TEXT = ('reply_prompts.txt', 'reply_patterns.txt')
FILES = (*TEXT, 'reply_course.py', 'market_fit.py')
ASK = dict(choice='', stock='', weight='item', vague='', resolve='item')
SAY = dict(choice='item', stock='item', weight='item amount', missing='item', clarify='a b')


def patterns(file, fields, count):
    groups = defaultdict(list)
    section = None
    for line in (ROOT/file).read_text('utf-8-sig').splitlines():
        if not line or line.startswith('#'):
            continue
        if line.startswith('[') and line.endswith(']'):
            section = line[1:-1]
            continue
        pair = line.split('|')
        if section not in fields or len(pair) != 2 or not all(pair):
            raise ValueError('Invalid bilingual phrase')
        for pattern in pair:
            keys = [key for _, key, _, _ in Formatter().parse(pattern) if key]
            if sorted(keys) != sorted(fields[section].split()):
                raise ValueError('Wrong placeholders')
        groups[section].append(pair)
    if set(groups) != set(fields) or any(len(v) != count for v in groups.values()):
        raise ValueError('Incomplete forms')
    return dict(groups)


def templates():
    return patterns(TEXT[0], ASK, 12), patterns(TEXT[1], SAY, 4)


def readers(part):
    names, bank = vocabulary()[part], phrases()
    return [ReadBack(bank, PARTS[part][1], names, ar) for ar in (0, 1)]


def lessons(rows, part):
    questions, responses = templates()
    parsers = readers(part)
    styles = PARTS[part][1]
    rng = random.Random(SEED+styles.start)
    for i, row in enumerate(rows):
        ar = int(row['lang'] == 'ar')
        if i % 12 == 0:
            ask = {k: rng.choice(styles) for k in ASK}
            reply = {k: rng.randrange(4) for k in SAY}
        parser = parsers[ar]
        messages = row['messages']
        topic, answer, missing, _, _ = parser(messages)
        if topic != row['topic'] or answer != row['answer'] or missing != row['missing']:
            raise ValueError('Changed original')
        prior = messages[:-1]
        item = answer
        if topic == 'weight':
            _, request = parser.parse(['ask_weight'], messages[-1]['content'])
            item = request['target']

        def question(key):
            return dict(role='user', content=questions[key][ask[key]][ar].format(item=item))

        def example(key, turns, target):
            return dict(lang=row['lang'], topic=key, messages=turns, answer=target,
                        source='reply', evidence=i, record=row['record'], side=row['side'],
                        missing=missing if key != 'clarify' else False)

        kind = 'missing' if missing else topic
        full = responses[kind][reply[kind]][ar].format(item=item, amount=answer)
        yield example(topic, prior+[question(topic)], full)
        if topic == 'weight':
            _, note = parser.parse(['weight'], messages[-3]['content'])
            vague = prior+[question('vague')]
            clarify = responses['clarify'][reply['clarify']][ar].format(a=note['a'], b=note['b'])
            yield example('clarify', vague, clarify)
            turns = vague+[dict(role='assistant', content=clarify), question('resolve')]
            yield example('resolve', turns, full)


def build(args):
    if args.output.exists():
        raise ValueError('Use a new output folder')
    meta = verify(args)
    args.output.mkdir()
    manifest = dict(files={k: digest(ROOT/k) for k in FILES}, seed=SEED, audit=args.signature,
                    vocabulary=digest(args.vocab), purpose='pending review', splits={})
    for part in PARTS:
        source = split(args.course, meta, part)
        generated = list(lessons(source, part))
        groups = Counter(row['lang']+'-'+row['topic'] for row in generated)
        output = args.output/(part+'.json')
        write(output, generated)
        manifest['splits'][part] = dict(total=len(generated), groups=dict(groups), sha256=digest(output))
        print(part, len(generated), groups)
    write(args.output/'manifest.json', manifest)
    print(digest(args.output/'manifest.json'))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'vocab', 'audit', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--signature', required=True)
    build(parser.parse_args())
