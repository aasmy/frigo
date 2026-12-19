"""Bilingual evidence-reading practice using screened public nutrient records."""
import argparse
from collections import Counter, defaultdict
from decimal import Decimal
from pathlib import Path
import random
import re

from dialogues import DATA, example
from experiment import digest, read, write
from foods import DIGEST, SOURCE, records

NAMES = {
    '1003': ('Protein', 'protein', 'بروتين'),
    '1004': ('Total lipid (fat)', 'fat', 'دهون'),
    '1005': ('Carbohydrate, by difference', 'carbohydrate', 'كربوهيدرات'),
    '1079': ('Fiber, total dietary', 'dietary fiber', 'ألياف'),
}
ABSENT = ('unavailable', 'غير مذكور')
# Split by food group before pairing. Exclude infant products.
SPLIT = {'9': 'development', '12': 'reserved'}
SEED = 193


def verified(archive, blocked):
    dictionary = {r['id']: (r['name'], r['unit_name']) for r in records(archive, 'nutrient')}
    if any(dictionary.get(k) != (v[0], 'G') for k, v in NAMES.items()):
        raise ValueError('Unexpected nutrient dictionary')
    foods = {}
    for r in records(archive, 'food'):
        key = int(r['fdc_id'])
        title = r['description'].strip()
        if key in blocked or r['food_category_id'] == '3':
            continue
        if (len(title) > 90 or not title or re.search(r'[|@\r\n]|https?://|www\.', title, re.I)
                or r['data_type'] != 'sr_legacy_food'):
            continue
        if key in foods:
            raise ValueError('Duplicate record')
        foods[key] = dict(id=key, title=title, category=r['food_category_id'], values={})
    for r in records(archive, 'food_nutrient'):
        key, nutrient = int(r['fdc_id']), r['nutrient_id']
        if key not in foods or nutrient not in NAMES:
            continue
        value = Decimal(r['amount'])
        fields = foods[key]['values']
        if not value.is_finite() or not 0 <= value <= 100 or nutrient in fields:
            raise ValueError('Invalid or duplicate value')
        fields[nutrient] = format(value, 'f')
    titles = Counter(r['title'].casefold() for r in foods.values())
    groups = defaultdict(list)
    for food in foods.values():
        if len(food['values']) == len(NAMES) and titles[food['title'].casefold()] == 1:
            groups[SPLIT.get(food['category'], 'practice')].append(food)
    return groups


def request(ar, tag, nutrient, variant):
    name = NAMES[nutrient][ar+1]
    absent = ABSENT[ar]
    if ar:
        return (
            f'من هالسجل، قديش في {name} بالخيار {tag}؟ اكتب الكمية مع الوحدة ورقم FDC، أو «{absent}».',
            f'اقرأ سطر {tag} بس. بدي كمية ال{name} بالغرام ورقم FDC. إذا ما مكتوبة جاوب «{absent}».',
            f'شو قيمة ال{name} للصنف {tag}؟ جاوب بالكمية ووحدتها ورقم FDC، أو «{absent}» إذا ناقصة.',
            f'بالجدول، سطر {tag} فيه قياس ال{name}؟ رجّع المقدار مع الوحدة ورقم FDC أو «{absent}».',
        )[variant]
    return (
        f'How much {name} is listed for {tag}? Give grams and the FDC number or “{absent}”.',
        f'Check row {tag} for {name}. Reply with the quantity, unit and FDC number or “{absent}”.',
        f'For option {tag}, report {name} in grams with its FDC number. Say “{absent}” if omitted.',
        f'Read the {name} measurement on line {tag}. Give the amount with unit and FDC number or “{absent}”.',
    )[variant]


def make_pair(target, other, nutrient, position, variant, rng):
    if target['id'] == other['id'] or position not in (0, 1):
        raise ValueError('Invalid evidence pair')
    remaining = [k for k in NAMES if k != nutrient]
    rng.shuffle(remaining)
    shared, substitute, distractor = remaining
    # Both rows always show two fields. Change just one slot in the requested row.
    swap = rng.randrange(2)
    distractor_first = rng.randrange(2)
    other_field = nutrient if rng.randrange(2) else rng.choice([shared, substitute])
    for ar, lang in enumerate(('en', 'ar')):
        tags = ('AB', 'أب')[ar]
        unit = ('g', 'غ')[ar]
        question = request(ar, tags[position], nutrient, variant)
        for hidden in (False, True):
            mapping = [target, other] if not position else [other, target]
            lines = [('USDA per 100 g', 'USDA لكل 100 غ')[ar]]
            for i, food in enumerate(mapping):
                if i == position:
                    keys = [shared, substitute if hidden else nutrient]
                    reverse = swap
                else:
                    keys = [distractor, other_field]
                    reverse = distractor_first
                if reverse:
                    keys.reverse()
                values = [f"{NAMES[k][ar+1]} {food['values'][k]} {unit}" for k in keys]
                lines.append(' | '.join([tags[i], food['title'], f"FDC {food['id']}", *values]))
            answer = ABSENT[ar] if hidden else f"{target['values'][nutrient]} {unit} FDC {target['id']}"
            yield example(lang, 'measurement', question, answer, '\n'.join(lines), source='ledger',
                          record=target['id'], other=other['id'], position=position, nutrient=nutrient,
                          hidden=hidden)


def generate(foods, seed):
    if len(foods) < 8:
        raise ValueError('Insufficient distinct records')
    rng = random.Random(seed)
    foods = sorted(foods, key=lambda r: r['id'])
    rng.shuffle(foods)
    choices = [(k, i) for k in NAMES for i in range(2)]
    for i, target in enumerate(foods):
        if i % 8 == 0:
            rng.shuffle(choices)
        key, position = choices[i % 8]
        other = next(foods[(i+j) % len(foods)] for j in range(1, len(foods))
                     if foods[(i+j) % len(foods)]['values'][key] != target['values'][key])
        yield from make_pair(target, other, key, position, rng.randrange(4), rng)


def build(archive, out, courses):
    if out.exists():
        raise ValueError('Use an unused directory')
    blocked = {row[0] for row in read(DATA).values()}
    exclusions = {}
    for course in courses:
        meta = read(course/'manifest.json')
        sha = digest(course/'manifest.json')
        if sha in exclusions:
            raise ValueError('Duplicate exclusion set')
        exclusions[sha] = {}
        for split in ('validation', 'test', 'blind'):
            path = course/(split+'.json')
            actual = digest(path)
            if actual != meta['splits'][split]['sha256']:
                raise ValueError('Changed held inputs')
            exclusions[sha][split] = actual
            blocked.update(int(k) for k in re.findall(r'(?<!\d)\d{6}(?!\d)', path.read_text('utf8')))
    groups = verified(archive, blocked)
    if set(groups) != {'practice', 'development', 'reserved'}:
        raise ValueError('Missing record group')
    out.mkdir(parents=True, exist_ok=False)
    summary = {}
    for i, name in enumerate(('practice', 'development', 'reserved')):
        foods = groups[name]
        rows = list(generate(foods, SEED+i))
        path = out/(name+'.json')
        write(path, rows)
        summary[name] = dict(foods=len(foods), rows=len(rows), sha256=digest(path),
                             groups=dict(Counter(r['nutrient'] for r in rows)))
    write(out/'manifest.json', dict(source=SOURCE, archive=DIGEST, nutrition=digest(DATA),
          exclusions=exclusions, blocked=sorted(blocked), splits=summary, seed=SEED,
          status='inspect before use', code={n: digest(Path(__file__).with_name(n))
          for n in ('measurement_cards.py', 'foods.py', 'dialogues.py', 'experiment.py')}))
    print(summary)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('archive', type=Path)
    parser.add_argument('out', type=Path)
    parser.add_argument('courses', type=Path, nargs='+')
    args = parser.parse_args()
    build(args.archive, args.out, args.courses)
