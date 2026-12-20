"""Generate paired fictional shopping conversations for offline research."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path
import random
from string import Formatter

from answer_fields import fold
from dialogues import example
from experiment import digest, write
from pantry_course import FILE, cards

SEED = 651
ROOT = Path(__file__).parent
FILES = ('market_course.py', 'market_names.txt', 'market_phrases.txt', FILE,
         'pantry_course.py', 'dialogues.py', 'answer_fields.py', 'boundaries.py')
FIELDS = dict(opening='items', first='old', choice='pick', stock='a b',
              weight='a b x y', ask_choice='', ask_stock='', ask_weight='target none')
PARTS = dict(train=(1800, range(8)), development=(120, range(8, 10)), test=(120, range(10, 12)))
UNKNOWN = [('unrecorded', 'مش مسجّل'), ('unknown', 'غير معروف'), ('no weight', 'بلا وزن'),
           ('not available', 'مو متوفر'), ('missing', 'ناقص'), ('no entry', 'ما انكتب')]


def phrases():
    groups = defaultdict(list)
    group = None
    for line in (ROOT/'market_phrases.txt').read_text('utf-8-sig').splitlines():
        if not line or line.startswith('#'):
            continue
        if line.startswith('[') and line.endswith(']'):
            group = line[1:-1]
            continue
        pair = tuple(line.split('|'))
        if len(pair) != 2 or group not in FIELDS:
            raise ValueError('Malformed pattern')
        for pattern in pair:
            names = [key for _, key, _, _ in Formatter().parse(pattern) if key]
            required = FIELDS[group].split()
            if group == 'choice' and 'old' in names:
                required.append('old')
            if sorted(names) != sorted(required):
                raise ValueError('Missing or extra field')
        groups[group].append(pair)
    if groups.keys() != FIELDS.keys() or any(len(v) != 12 for v in groups.values()):
        raise ValueError('Unbalanced template groups')
    return dict(groups)


def vocabulary():
    seen = [set(), set()]
    items = []
    for (_, en), (_, ar) in cards((ROOT/FILE).read_text('utf-8-sig').splitlines()):
        for pair in zip(en, ar, strict=True):
            if all(fold(x) not in s for x, s in zip(pair, seen)):
                items.append(pair)
                for x, s in zip(pair, seen):
                    s.add(fold(x))
    for line in (ROOT/'market_names.txt').read_text('utf-8-sig').splitlines():
        if not line or line.startswith('#'):
            continue
        pair = tuple(line.split('|'))
        if len(pair) != 2 or any(not x or fold(x) in s for x, s in zip(pair, seen)):
            raise ValueError('Unpaired or ambiguous name')
        items.append(pair)
        for x, s in zip(pair, seen):
            s.add(fold(x))
    random.Random(SEED).shuffle(items)
    return dict(train=items[:-40], development=items[-40:-20], test=items[-20:])


def sample(names, rng):
    # Do not put a name and a longer form of the same name in one pantry.
    for _ in range(100):
        trio = rng.sample(names, 3)
        if all(f' {fold(a)} ' not in f' {fold(b)} ' for lang in zip(*trio)
               for a in lang for b in lang if a != b):
            return trio
    raise ValueError('Ambiguous vocabulary')


def generate(split, names, bank, count=None):
    n, styles = PARTS[split]
    rng = random.Random(SEED+styles.start)
    seen = set()
    for record in range(n if count is None else count):
        for _ in range(100):
            trio = sample(names, rng)
            key = tuple(sorted(trio))
            if key not in seen:
                seen.add(key)
                break
        else:
            raise ValueError('Too few different kitchens')
        order = rng.sample(range(3), 3)
        style = {k: rng.choice(styles) for k in FIELDS}
        repeat = rng.choice(styles)
        connector = rng.choice([(', ', '، '), (' / ', ' / '), (' • ', ' • '), ('\n', '\n')])
        unavailable = rng.choice(UNKNOWN)
        weights = rng.sample(range(11, 951), 3)
        eastern_digits = rng.random() < 0.6
        missing_pair = record % 4 != 0
        flip, reverse, swap = (rng.choice([0, 1]) for _ in range(3))
        for ar, lang in enumerate(('en', 'ar')):
            items = [p[ar] for p in trio]
            ack = ('Okay.', 'تمام.')[ar]

            def say(section, **kwargs):
                return bank[section][style[section]][ar].format(**kwargs)

            def number(value):
                text = str(value)
                if ar and eastern_digits:
                    return text.translate(str.maketrans('0123456789', '٠١٢٣٤٥٦٧٨٩'))
                return text

            opening = say('opening', items=connector[ar].join(items[i] for i in order))
            context, intro = (opening, []) if record % 3 == 0 else ('', [opening, ack])
            for topic in ('choice', 'stock', 'weight'):
                ask = 'ask_'+topic
                question = (say(ask, target=items[1], none=unavailable[ar])
                            if topic == 'weight' else say(ask))
                for side in (0, 1):
                    alt = side ^ flip
                    pick = 1+alt
                    other = 2-alt
                    past = intro.copy()
                    missing = False
                    if topic == 'choice':
                        start = 1 if record % 2 else 0
                        past.extend([say('first', old=items[start]), ack])
                        if start:
                            past.extend([bank['choice'][repeat][ar].format(
                                old=items[start], pick=items[0]), ack])
                        change = say(topic, old=items[0], pick=items[pick])
                        answer = items[pick]
                    elif topic == 'stock':
                        a, b = (0, other) if reverse else (other, 0)
                        change = say(topic, a=items[a], b=items[b])
                        answer = items[pick]
                    else:
                        missing = bool(alt and missing_pair)
                        value = number(weights[1 if missing_pair else 1+alt])
                        pairs = [(items[0], number(weights[0])),
                                 (items[2 if missing else 1], value)]
                        (a, x), (b, y) = pairs[::(-1 if swap else 1)]
                        change = say(topic, a=a, b=b, x=x, y=y)
                        answer = unavailable[ar] if missing else value
                    yield example(lang, topic, question, answer, context, past+[change, ack],
                                  source='market', record=record, side=side, missing=missing)


def build(output):
    if output.exists():
        raise ValueError('Use an unused destination')
    bank, names = phrases(), vocabulary()
    output.mkdir()
    manifest = dict(seed=SEED, purpose='pending audit', files={f: digest(ROOT/f) for f in FILES},
                    splits={})
    for split, (n, styles) in PARTS.items():
        rows = list(generate(split, names[split], bank))
        groups = Counter(r['lang']+'-'+r['topic'] for r in rows)
        path = output/(split+'.json')
        write(path, rows)
        manifest['splits'][split] = dict(sha256=digest(path), groups=dict(groups),
                                         patterns=list(styles), names=names[split], records=n)
        print(split, len(rows), len(names[split]), groups)
    write(output/'manifest.json', manifest)
    print(digest(output/'manifest.json'))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('output', type=Path)
    build(**vars(parser.parse_args()))
