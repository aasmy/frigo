"""Keep the prompt distribution and tailor clarification targets to each request."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path

from boundaries import normalize
from history_course import save
from lessons import cards, lines

ROOT = Path(__file__).parent
TEXT = 'clarification_answers.txt'
ACTIONS = ('missing', 'outside')


def mappings():
    questions = defaultdict(list)
    for source in ('lesson_questions.txt', 'more_questions.txt'):
        for split, action, en, ar in lines(source, 4):
            if split == 'train' and action in ACTIONS:
                questions[action].append((en, ar))
    result = {}
    for line in (ROOT/TEXT).read_text('utf-8-sig').splitlines():
        if not line or line.startswith('#'):
            continue
        action, index, en, ar = line.split('|')
        key = action, int(index)
        if key in result or not en.strip() or not ar.strip():
            raise ValueError('Duplicate or empty answer')
        result[key] = (en, ar)
    if set(result) != {(action, i) for action in ACTIONS for i in range(len(questions[action]))}:
        raise ValueError('Unmatched pattern')
    lookup = {}
    for card in cards():
        if card['split'] != 'train':
            continue
        lang = card['lang']
        slot = int(lang == 'ar')
        for (action, index), answers in result.items():
            request = questions[action][index][slot].format(**card)
            key = (lang, 'card_'+action, card['fdc'], request)
            if key in lookup:
                raise ValueError('Ambiguous prompt')
            lookup[key] = (index, answers[slot].format(**card))
    return lookup


def revise(rows):
    lookup = mappings()
    counts = Counter()
    fresh = []
    for row in rows:
        if row['topic'] in ('card_missing', 'card_outside'):
            key = (row['lang'], row['topic'], row['ref'], row['messages'][-1]['content'])
            if key not in lookup:
                raise ValueError('Unknown training request')
            index, answer = lookup.pop(key)
            counts[row['lang'], row['topic'], index] += 1
            row = dict(row, answer=answer)
        fresh.append(row)
    if len(counts) != 72 or set(counts.values()) != {8}:
        raise ValueError('Incomplete pattern coverage')
    frequency = Counter((r['lang'], normalize(r['answer'])) for r in fresh)
    if max(frequency.values()) > 18:
        raise ValueError('Excessive answer repetition')
    return fresh


def build(base, vocabulary, out):
    from posttrain import load_course

    original, meta = load_course(base)
    updated = dict(original, train=revise(original['train']))
    save(base, updated, meta, vocabulary, out, ('clarification_course.py', TEXT))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('base', 'vocabulary', 'out'):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    build(args.base, args.vocabulary, args.out)
