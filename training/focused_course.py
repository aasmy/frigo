"""Isolate grounded kitchen instruction from unverified reference continuations."""
import argparse
from collections import Counter
from pathlib import Path

from history_course import save

EXCLUDE = {('cookbook', 'ingredients'), ('encyclopedia', 'definition'), ('cooking', 'discussion')}
LOCAL = {'comparison', 'meal', 'substitution', 'technique', 'nutrition', 'safety', 'medical',
         'scope', 'shopping', 'clarify', 'revision', 'uncertainty', 'followup'}


def select(rows):
    kept = []
    excluded = Counter()
    for row in rows:
        topic = row['topic']
        source = row.get('source')
        if (source, topic) in EXCLUDE:
            excluded[source] += 1
            continue
        if not ((source is None and topic in LOCAL)
                or (source == 'recipe' and topic in {
                    'card_start', 'card_finish', 'card_swap', 'card_raw', 'card_missing',
                    'card_outside', 'card_choice'})
                or (source == 'history' and topic in {'opening', 'middle', 'recall'})):
            raise ValueError('Unclassified source or topic')
        kept.append(row)
    return kept, dict(excluded)


def build(base, vocabulary, out):
    from posttrain import load_course

    rows, meta = load_course(base)
    kept, excluded = select(rows['train'])
    if set(excluded) != {k for k, _ in EXCLUDE}:
        raise ValueError('Expected the original mixed source groups')
    save(base, dict(rows, train=kept), meta, vocabulary, out, ('focused_course.py',))
    print('Excluded training groups', excluded)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('base', 'vocabulary', 'out'):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    build(args.base, args.vocabulary, args.out)
