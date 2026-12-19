"""Balanced edits to fictional shopping lists. This module never fits weights."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path
import random
import re

from boundaries import normalize
from dialogues import example
from experiment import digest
from history_course import save
from pantry_course import FILE, cards, extend

# Different languages share the same shuffled item positions and gram amounts.
PICK = (
    ('Replace my earlier choice with {item}.', 'بدّل الاختيار القديم وخلي {item}.'),
    ('Actually, put {item} on the list instead.', 'لأ، سجّل {item} بدل اللي قلتلك عنه.'),
    ('Scratch that. I choose {item}.', 'بطّلت، هلق بختار {item}.'),
    ('Please change my selection to {item}.', 'غيّر طلبي وخليه {item}.'),
)
USED = (
    ('I finished both {a} and {b}.', 'خلصت {a} وكمان {b}.'),
    ('Remove {a} and {b} from my stock.', 'شيل {a} ومعه {b} من الموجود.'),
    ('I have run out of {a} and {b}.', 'ما ضل عندي لا {a} ولا {b}.'),
    ('I used the last of {a} and {b}.', 'استهلكت كل شي عندي من {a} ومن {b}.'),
)
QUESTIONS = {
    'latest': [
        ('Name the one item on my shopping list.', 'شو اسم الغرض الوحيد بقائمة المشتريات؟'),
        ('After my edit, what am I buying? Name only.', 'بعد التعديل شو رح اشتري؟ الاسم بس.'),
    ],
    'remaining': [
        ('What is the last item left? Name it.', 'شو اسم آخر غرض ضلّ عندي؟'),
        ('Give me the name of the ingredient I still have.', 'اكتب اسم المكوّن اللي لسه عندي.'),
    ],
    'recorded': [
        ('How many grams did I record for {item}? Number only, or “not listed”.',
         'قديش سجّلت وزن {item} بالغرام؟ رقم بس أو «مو مسجّل».'),
        ('Find the weight of {item} in grams. Give the number or “not listed”.',
         'طلعلي وزن {item} بالغرام من الورقة. اكتب الرقم أو «مو مسجّل».'),
    ],
}
UNKNOWN = ('not listed', 'مو مسجّل')


def generate(kitchens, seed=121):
    rng = random.Random(seed)
    for index, pair in enumerate(kitchens):
        slots = list(range(len(pair[0][1])))
        rng.shuffle(slots)
        for rotation in range(4):
            old, a, b = slots[:3]
            slots = slots[1:]+slots[:1]
            order = rng.sample([old, a, b], 3)
            weights = rng.sample(range(12, 381), 2)
            style = (index+rotation) % 4
            for ar, (title, items) in enumerate(pair):
                lang = ('en', 'ar')[ar]
                inventory = ' / '.join(items[i] for i in order)
                context = (f'دفتر المطبخ، {title}\nالمخزون: {inventory}' if ar
                           else f'Kitchen notebook, {title}\nStock: {inventory}')
                first = f'سجّل {items[old]} للتسوق.' if ar else f'Add {items[old]} to my shopping list.'
                ack = ('Noted.', 'سجّلت.')[ar]
                for topic, variants in QUESTIONS.items():
                    question = variants[rotation % 2][ar].format(item=items[a])
                    for side, selected in enumerate((a, b)):
                        other = (b, a)[side]
                        if topic == 'latest':
                            change = PICK[style][ar].format(item=items[selected])
                            history = [first, ack, change, ack]
                            answer = items[selected]
                        elif topic == 'remaining':
                            x, y = (other, old) if rotation % 2 else (old, other)
                            history = [USED[style][ar].format(a=items[x], b=items[y]), ack]
                            answer = items[selected]
                        else:
                            entries = [(items[old], weights[0]), (items[selected], weights[1])]
                            if rotation % 2:
                                entries.reverse()
                            note = ('Weighed today', 'وزنت اليوم')[ar]
                            unit = ('g', 'غ')[ar]
                            history = [note+'\n'+'\n'.join(f'{n} = {w} {unit}' for n, w in entries), ack]
                            answer = UNKNOWN[ar] if side else str(weights[1])
                        yield example(lang, topic, question, answer, context, history, source='notebook',
                                      record=index, variation=rotation, side=side)


def expected(row):
    # Recover the answer from the text shown to the model, without consulting
    # the generation order, side, hidden quantities or requested answer.
    messages = row['messages']
    ar = int(row['lang'] == 'ar')
    items = messages[0]['content'].splitlines()[-1].split(': ', 1)[1].split(' / ')
    if len(set(items)) != 3 or not all(items):
        raise ValueError('Ambiguous kitchen')
    note = messages[-3]['content']
    question = messages[-1]['content']
    topic = row['topic']
    variants = QUESTIONS[topic]
    if topic == 'recorded':
        targets = [x for x in items if any(v[ar].format(item=x) == question for v in variants)]
        lines = note.splitlines()
        if len(targets) != 1 or len(lines) != 3 or lines[0] != ('Weighed today', 'وزنت اليوم')[ar]:
            raise ValueError('Invalid request')
        table = {}
        for line in lines[1:]:
            match = re.fullmatch(r'(.+) = ([1-9][0-9]*) '+('g', 'غ')[ar], line)
            if not match or match[1] not in items or match[1] in table:
                raise ValueError('Invalid ledger entry')
            table[match[1]] = match[2]
        return table.get(targets[0], UNKNOWN[ar])
    if question not in [v[ar] for v in variants]:
        raise ValueError('Unexpected question')
    if topic == 'latest':
        found = [x for x in items if any(note == v[ar].format(item=x) for v in PICK)]
    else:
        used = [set((x, y)) for x in items for y in items if x != y and
                any(v[ar].format(a=x, b=y) == note for v in USED)]
        if len(used) != 1:
            raise ValueError('Ambiguous use')
        found = list(set(items)-used[0])
    if len(found) != 1:
        raise ValueError('Ambiguous selection')
    return found[0]


def check(rows):
    if not rows:
        raise ValueError('No new rows')
    groups = defaultdict(dict)
    for row in rows:
        if row['answer'] != expected(row):
            raise ValueError('Target differs from evidence')
        key = row['record'], row['variation'], row['topic']
        slot = row['lang'], row['side']
        if slot in groups[key]:
            raise ValueError('Duplicate variant')
        groups[key][slot] = row
    for group in groups.values():
        if set(group) != {(lang, side) for lang in ('en', 'ar') for side in (0, 1)}:
            raise ValueError('Incomplete translations')
        for side in (0, 1):
            positions = []
            for ar, lang in enumerate(('en', 'ar')):
                item = group[lang, side]
                if item['topic'] == 'recorded':
                    positions.append(None if item['answer'] == UNKNOWN[ar] else int(item['answer']))
                else:
                    inventory = item['messages'][0]['content'].splitlines()[-1].split(': ', 1)[1]
                    positions.append(inventory.split(' / ').index(item['answer']))
            if positions[0] != positions[1]:
                raise ValueError('Different selections across languages')
        for lang in ('en', 'ar'):
            left, right = group[lang, 0], group[lang, 1]
            a, b = left['messages'], right['messages']
            changed = [i for i, (x, y) in enumerate(zip(a, b, strict=True)) if x != y]
            if changed != [len(a)-3] or normalize(left['answer']) == normalize(right['answer']):
                raise ValueError('Invalid contrast')
    return len(groups)


def build(base, vocabulary, out):
    from posttrain import load_course
    from revision_check import cases, verify

    rows, meta = load_course(base)
    if digest(Path(__file__).with_name(FILE)) != meta['files'][FILE]:
        raise ValueError('Different inventory vocabulary')
    kitchens = cards((base/FILE).read_text('utf-8-sig').splitlines())
    extra = list(generate(kitchens))
    print(check(extra), 'bilingual contrasts', Counter(r['topic'] for r in extra))
    held = [row for name in ('test', 'validation', 'blind') for row in rows[name]]
    # The external evaluation contributes only exclusions, never a target.
    challenges = list(cases())
    verify(challenges, [extra])
    rows['train'] = extend(rows['train'], extra, held+challenges)
    save(base, rows, meta, vocabulary, out, ('notebook_course.py',))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('base', 'vocabulary', 'out'):
        parser.add_argument(name, type=Path)
    build(**vars(parser.parse_args()))
