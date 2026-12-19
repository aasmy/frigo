"""Supervise full bilingual replies using a selected recipe as evidence."""
import argparse
from collections import Counter
from pathlib import Path
import random
import re
import shutil

from boundaries import normalize
from dialogues import example
from experiment import digest, read, write
from lesson_variants import variants
from lessons import ACTIONS, DATA, ROOT, cards, lines, render

FILES = ('answer_course.py', 'answer_cards.txt', 'answer_prompts.txt', 'topping_turns.txt',
         'lesson_variants.py', 'lessons.py', 'lesson_cards.txt', 'lesson_questions.txt',
         'held_cards.txt', 'held_questions.txt', 'more_questions.txt', 'dialogues.py',
         'boundaries.py', 'experiment.py')


def evidence(card, order):
    """Supply the same fields for all tasks, independent of the answer."""
    value, source = card['kcal'], card['fdc']
    if card['lang'] == 'ar':
        fields = [f"المكوّن الرئيسي = {card['main']}",
                  f"الإضافة = {card['extra']}", f"البديل = {card['alternative']}",
                  f"١ = {card['prep']}", f"٢ = {card['serve']}",
                  f"الطاقة لكل 100 غ من المكوّن الرئيسي ني = {value:g} سعرة (USDA FDC {source})"]
    else:
        fields = [f"Main = {card['main']}", f"Topping = {card['extra']}",
                  f"Alternative = {card['alternative']}", f"1 = {card['prep']}",
                  f"2 = {card['serve']}",
                  f"Raw main per 100 g = {value:g} kcal (USDA FDC {source})"]
    return '\n'.join(fields[i] for i in order)


def order(rng):
    return rng.sample(range(6), 6)


def response(card, action, question, history, rng):
    answer = render(card, action)
    if history and history[1] == answer:
        history = []
    return example(card['lang'], 'card_'+action, question, answer,
                   evidence(card, order(rng)), history, source='recipe', ref=card['fdc'])


def switches(card, rng):
    ar = card['lang'] == 'ar'
    for index, (split, keep, swap, question, keep_ar, swap_ar, question_ar) in enumerate(
            lines('topping_turns.txt', 7)):
        if split != card['split']:
            continue
        context = evidence(card, order(rng))
        for previous, field in zip((keep_ar, swap_ar) if ar else (keep, swap),
                                   ('extra', 'alternative'), strict=True):
            name = card[field]
            answer = f'حطّ {name}.' if ar else f'Use {name}.'
            yield example(card['lang'], 'card_choice', question_ar if ar else question, answer,
                          context, (previous, 'تمام.' if ar else 'Got it.'), source='recipe',
                          ref=card['fdc'], pair=index, selected=name,
                          other=card['extra' if field == 'alternative' else 'alternative'])


def grounded():
    rng = random.Random(47)
    rows = {'train': [], 'validation': [], 'test': []}
    lessons, _ = variants()
    catalog = {(c['food'], c['lang']): c for c in cards() if c['split'] in ('train', 'dev')}
    positions = {c['food']: i for i, c in enumerate(
        c for c in catalog.values() if c['split'] == 'train' and c['lang'] == 'en')}
    for split, target in [('train', 'train'), ('dev', 'validation')]:
        for row in lessons[split]:
            card = catalog[row['food'], row['lang']]
            # Keep eight foods per wording in each language, with all priors represented.
            if split == 'train' and (row['template'] + positions[row['food']]) % 3:
                continue
            rows[target].append(response(card, row['action'], row['question'], row['history'], rng))
    held = list(cards('answer_cards.txt'))
    if {c['fdc'] for c in held} & {c['fdc'] for c in [*cards(), *cards('held_cards.txt')]}:
        raise ValueError('Repeated evaluation food')
    for card in held:
        for split, action, en, ar in lines('answer_prompts.txt', 4):
            if split != 'test' or action not in ACTIONS:
                raise ValueError('Unexpected evaluation prompt')
            question = (ar if card['lang'] == 'ar' else en).format(**card)
            rows['test'].append(response(card, action, question, [], rng))
    for card in [*catalog.values(), *held]:
        split = 'validation' if card['split'] == 'dev' else card['split']
        rows[split].extend(switches(card, rng))
    return rows


def last(row):
    return normalize(row['messages'][-1]['content'])


def assemble(base):
    additions = grounded()
    merged = {k: [*v, *additions.get(k, ())] for k, v in base.items() if k != 'train'}
    reserved = {last(r) for group in merged.values() for r in group}
    held = list(cards('answer_cards.txt'))
    names = [normalize(c['main']) for c in held]
    blocked = re.compile(r'(?<!\w)(?:ال)?(?:' + '|'.join(map(re.escape, names)) + r')(?!\w)')
    excluded = Counter()
    train = []
    seen = set()
    for row in [*additions['train'], *base['train']]:
        prompt = tuple(normalize(m['content']) for m in row['messages'])
        if last(row) in reserved:
            excluded['reserved question'] += 1
        elif blocked.search(' '.join((*prompt, normalize(row['answer'])))):
            excluded['reserved ingredient'] += 1
        elif prompt in seen:
            excluded['duplicate'] += 1
        else:
            train.append(row)
            seen.add(prompt)
    merged['train'] = train
    return merged, dict(excluded)


def build(original, vocabulary, output):
    from posttrain import encode_turn, load_course
    from tokenizers import Tokenizer

    base, meta = load_course(original)
    if meta['vocabulary'] != digest(vocabulary):
        raise ValueError('Different vocabulary')
    tok = Tokenizer.from_file(str(vocabulary))
    rows, excluded = assemble(base)
    lengths = {split: max(len(encode_turn(tok, row, True)[0]) for row in group)
               for split, group in rows.items() if split != 'blind'}
    output.mkdir(exist_ok=False, parents=True)
    summary = dict(original=digest(original/'manifest.json'), vocabulary=digest(vocabulary),
                   nutrition=digest(DATA), rejected=excluded, max_tokens=lengths, splits={}, files={})
    for name in (*FILES, 'posttrain.py'):
        shutil.copyfile(ROOT/name, output/name)
        summary['files'][name] = digest(output/name)
    for split, group in rows.items():
        path = output/(split+'.json')
        write(path, group)
        summary['splits'][split] = dict(total=len(group), sha256=digest(path),
            groups=dict(Counter(r['lang']+'-'+r['topic'] for r in group)))
    write(output/'manifest.json', summary)
    print('Maximum length', lengths, 'excluded', excluded)
    for key, group in rows.items():
        print(key, len(group), Counter(r['lang'] for r in group),
              Counter(r['topic'] for r in group if r['topic'].startswith('card_')))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for field in ('original', 'vocabulary', 'output'):
        parser.add_argument(field, type=Path)
    args = parser.parse_args()
    build(args.original, args.vocabulary, args.output)
