"""Balanced prior turns, unchanged regression set and a new blinded split."""
import argparse
from collections import defaultdict
from pathlib import Path

from boundaries import normalize
from lessons import ACTIONS, build, cards, export, lines, render

PRIORS = {
    'none': None,
    'start': ('How do I begin?', 'من وين ببدأ؟'),
    'finish': ('What goes on at the end?', 'شو بضيف بآخر شي؟'),
    'swap': ('What can stand in for the topping?', 'شو بحط بدل الإضافة؟'),
}


def example(card, question, action, prior, index):
    lang = card['lang']
    history = [] if prior == 'none' else [
        PRIORS[prior][int(lang == 'ar')], render(card, prior)]
    return dict(food=card['food'], lang=lang, question=question.format(**card),
                history=history, prior=prior, template=index, action=action,
                answer=render(card, action) if action in ACTIONS else None)


def variants():
    data = build()
    templates = defaultdict(list)
    for source in ('lesson_questions.txt', 'more_questions.txt', 'held_questions.txt'):
        for split, action, en, ar in lines(source, 4):
            if split != 'train' and source != 'held_questions.txt':
                continue
            if action not in ACTIONS and (split != 'test' or action not in ('reject', 'guard')):
                raise ValueError('Invalid target')
            templates[split, action].append((en, ar))

    data['train'] = []
    records = list(cards())
    prior_keys = tuple(PRIORS)
    for lang in ('en', 'ar'):
        train = [c for c in records if c['split'] == 'train' and c['lang'] == lang]
        for index, card in enumerate(train):
            for action in ACTIONS:
                for i, pair in enumerate(templates['train', action]):
                    # Each wording occurs equally often with all four histories.
                    prior = prior_keys[(index + i) % len(PRIORS)]
                    data['train'].append(example(card, pair[int(lang == 'ar')], action, prior, i))

    held = list(cards('held_cards.txt'))
    if {c['fdc'] for c in held} & {c['fdc'] for c in records}:
        raise ValueError('Held food overlaps a prior partition')
    for card in held:
        card['split'] = 'fresh'
        for action in (*ACTIONS, 'reject', 'guard'):
            group = 'fresh' if action in ACTIONS else action
            for i, pair in enumerate(templates['test', action]):
                for prior in PRIORS if group == 'fresh' else ['none']:
                    row = example(card, pair[int(card['lang'] == 'ar')], action, prior, i)
                    data.setdefault(group, []).append(row)

    seen = {}
    for group, items in data.items():
        for row in items:
            key = normalize(row['question'])
            if seen.setdefault(key, (group, row['action'])) != (group, row['action']):
                raise ValueError('Repeated question across partitions or labels')
    return data, records + held


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('output', type=Path)
    export(parser.parse_args().output, *variants(), extra=(
        'lesson_variants.py', 'held_cards.txt', 'more_questions.txt', 'held_questions.txt'))
