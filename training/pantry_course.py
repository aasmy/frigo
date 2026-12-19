"""Teach list differences from supplied records using fictional kitchens."""
import argparse
from collections import Counter
from pathlib import Path
import random

from boundaries import normalize
from dialogues import example
from history_course import save

FILE = 'pantry_lists.txt'
TASKS = [
    ('I already have these', 'هدول عندي', 'Got it.', 'تمام.',
     'What do I still need? Give just the item or say "Nothing".',
     'شو ضل ناقص؟ بس الاسم أو قل «ولا شي».', 'Nothing', 'ولا شي'),
    ("Here's what I found at home", 'هي اللي لقيته بالبيت', 'Noted.', 'عرفت شو عندك.',
     'Check the list. Name the missing ingredient alone or say "All set".',
     'قارن مع الوصفة. عطيني اسم الناقص لحاله أو قل «كله موجود».', 'All set', 'كله موجود'),
    ('In my kitchen', 'بمطبخي', 'Understood.', 'فهمت عليك.',
     'Which recipe item should I buy? Only the name, or "None" if I have everything.',
     'أي مكوّن لازم اشتريه؟ جاوب بالاسم بس أو «ما في» إذا عندي الكل.', 'None', 'ما في'),
    ('Items in my basket', 'هالأغراض بسلّتي', 'Okay.', 'ماشي.',
     'Did I forget something? Reply with just its name or "No".',
     'نسيت شي من مكونات الوصفة؟ رد بالاسم بس أو قل «لا».', 'No', 'لا')
]


def cards(lines):
    seen = set()
    for line in lines:
        if not line or line.startswith('#'):
            continue
        en, ar, ingredients, arabic = line.split('|')
        pair = [(en, ingredients.split(';')), (ar, arabic.split(';'))]
        if len(pair[0][1]) != len(pair[1][1]):
            raise ValueError('Missing translation')
        for title, items in pair:
            names = {normalize(x) for x in items}
            if (not title or normalize(title) in seen or len(items) != len(names)
                    or '' in names or not 4 <= len(items) <= 10):
                raise ValueError('Duplicate or ambiguous recipe list')
            seen.add(normalize(title))
        yield pair


def additions(pairs):
    rng = random.Random(119)
    for index, pair in enumerate(pairs):
        n = len(pair[0][1])
        order = rng.sample(range(n), n)
        stock = rng.sample(range(n), n)
        task = TASKS[index % len(TASKS)]
        for slot, (title, items) in enumerate(pair):
            context = ('Recipe card for ', 'مكونات وصفة ')[slot]+title+'\n'
            context += '\n'.join('- '+items[i] for i in order)
            for missing in [*range(n), None]:
                prev = task[slot]+'\n'+'\n'.join('- '+items[i] for i in stock if i != missing)
                target = items[missing] if missing is not None else task[6+slot]
                history = [prev, task[2+slot]]
                if index % 3 == 1:
                    history.extend([('Include everything on the card.', 'احسب كل اللي عالبطاقة.')[slot],
                                    ('Sure.', 'أكيد.')[slot]])
                yield example(('en', 'ar')[slot], 'pantry_check', task[4+slot], target,
                              context, history, source='pantry', dish=title, missing=missing)


def extend(train, new, held):
    protected = {normalize(r['messages'][-1]['content']) for r in held}
    seen = {tuple(normalize(m['content']) for m in r['messages']) for r in train}
    for row in new:
        key = tuple(normalize(m['content']) for m in row['messages'])
        if key[-1] in protected or key in seen:
            raise ValueError('Overlapping kitchen prompt')
        seen.add(key)
    return train + new


def build(base, vocabulary, out):
    from posttrain import load_course

    rows, meta = load_course(base)
    new = list(additions(cards(Path(__file__).with_name(FILE).read_text('utf-8-sig').splitlines())))
    held = [r for key in ('validation', 'test', 'blind') for r in rows[key]]
    rows['train'] = extend(rows['train'], new, held)
    print(Counter((r['lang'], r['missing'] is None) for r in new))
    save(base, rows, meta, vocabulary, out, ('pantry_course.py', FILE))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('base', 'vocabulary', 'out'):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    build(args.base, args.vocabulary, args.out)
