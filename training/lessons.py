"""Paired recipe lessons for constrained action selection on a selected food."""
import argparse
from collections import Counter
import json
from pathlib import Path
import shutil

from boundaries import normalize
from dialogues import DATA, FOODS
from experiment import digest, write

ROOT = Path(__file__).parent
SPLITS = ('train', 'dev', 'test')
ACTIONS = ('start', 'finish', 'swap', 'raw', 'missing', 'outside')
LABELS = 'ABCDEF'


def lines(name, length):
    for i, line in enumerate((ROOT/name).read_text('utf-8-sig').splitlines(), 1):
        if not line or line.startswith('#'):
            continue
        parts = line.split('|')
        if len(parts) != length or parts[0] not in SPLITS or not all(s.strip() for s in parts):
            raise ValueError(f'Bad lesson at {name} line {i}')
        yield parts


def cards(source='lesson_cards.txt'):
    seen = set()
    for split, food, arabic, extra, extra_ar, alt, alt_ar, first, first_ar, last, last_ar in lines(
            source, 11):
        fdc, raw, energy, *_ = FOODS[food]
        if not raw or fdc in seen:
            raise ValueError('Repeated or unverified source '+food)
        seen.add(fdc)
        for lang, main, finish, substitute, prep, serve in (
                ('en', food, extra, alt, first, last),
                ('ar', arabic, extra_ar, alt_ar, first_ar, last_ar)):
            yield dict(split=split, food=food, lang=lang, main=main, extra=finish,
                       alternative=substitute, prep=prep, serve=serve, fdc=fdc, kcal=energy)


def render(card, action):
    """Render only from a known card and verified raw-food record."""
    ar = card['lang'] == 'ar'
    name, alt = card['main'], card['alternative']
    value, source = card['kcal'], card['fdc']
    if action == 'start':
        return card['prep']
    if action == 'finish':
        return card['serve']
    if action == 'swap':
        return f'جرّب {alt} بدل الإضافة الأخيرة.' if ar else f'Try {alt} instead of the finishing ingredient.'
    if action == 'raw':
        text = (f'{name} ني، لكل 100 غ تقريباً {value:g} سعرة.' if ar else
                f'Raw {name} has about {value:g} kcal per 100 g.')
        return text + f' USDA FDC {source}'
    if action == 'missing':
        return ('شو المكونات وقديش حطّيت من كل واحد؟ وقديش أكلت من الكمية؟ فيني أعطيك تقدير.' if ar else
                'What ingredients and amounts did you use, and how much of the batch did you eat? I can estimate.')
    if action == 'outside':
        return ('فيني ساعدك بالطبخ والتغذية. بدّك نكمّل الوصفة؟' if ar else
                'I can help with cooking and nutrition. Want to get back to the recipe?')
    raise ValueError('Unknown action')


def build():
    prompts, held = {}, set()
    for split, action, en, ar in lines('lesson_questions.txt', 4):
        if action not in ACTIONS:
            raise ValueError('Unknown label')
        for lang, text in [('en', en), ('ar', ar)]:
            if normalize(text) in held:
                raise ValueError('Repeated question template')
            held.add(normalize(text))
            prompts.setdefault((split, action, lang), []).append(text)
    result = {s: [] for s in SPLITS}
    for card in cards():
        split, lang = card['split'], card['lang']
        for action in ACTIONS:
            templates = prompts[split, action, lang]
            for i, text in enumerate(templates):
                question = text.format(**card)
                turns = []
                if i >= len(templates)//2 or (action == 'finish' and i == 0):
                    prev = 'finish' if action == 'start' or (action != 'finish' and i % 2) else 'start'
                    prior = dict(en=('How do I begin?', 'What goes on at the end?'),
                                 ar=('من وين ببدأ؟', 'شو بضيف بآخر شي؟'))[lang][int(prev == 'finish')]
                    turns = [prior, render(card, prev)]
                result[split].append(dict(lang=lang, food=card['food'], question=question,
                                          history=turns, action=action, answer=render(card, action),
                                          template=i))
    groups = {}
    for split, rows in result.items():
        for row in rows:
            key = normalize(row['question'])
            if groups.setdefault(key, split) != split:
                raise ValueError('Prompt overlaps another partition')
    return result


def export(out, rows=None, records=None, extra=()):
    if rows is None:
        rows = build()
    out.mkdir(parents=True, exist_ok=False)
    for name in ('lessons.py', 'lesson_cards.txt', 'lesson_questions.txt', 'dialogues.py',
                 'boundaries.py', 'experiment.py', *extra):
        shutil.copyfile(ROOT/name, out/name)
    write(out/'cards.json', list(cards()) if records is None else records)
    counts = {}
    for split, items in rows.items():
        write(out/(split+'.json'), items)
        counts[split] = dict(targets=len(items), foods=len({r['food'] for r in items}),
                             questions=len({normalize(r['question']) for r in items}),
                             followups=sum(bool(r['history']) for r in items),
                             actions=dict(Counter(r['lang']+'-'+r['action'] for r in items)))
    manifest = dict(counts=counts, nutrition=digest(DATA),
                    files={p.name: digest(p) for p in sorted(out.iterdir())})
    write(out/'manifest.json', manifest)
    print(json.dumps(counts))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('output', type=Path)
    export(parser.parse_args().output)
