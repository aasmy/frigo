"""Compare two locked field readers on the same held wording."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path

import torch

from experiment import digest, read, write
from field_selector import encode, predict, verified, words
from focused_fit import Guard
from reader_panel import panel
from selector_review import frozen


def inspect(questions, originals, predictions):
    totals = defaultdict(Counter)
    for row, chosen in zip(questions, predictions, strict=True):
        _, ar, slots = originals[row['index']]
        expected = row['target']
        if not 0 <= chosen <= 4:
            raise ValueError('Invalid decision')
        lang = ('en', 'ar')[ar]
        for group in ('all', lang, row['group'], lang+'-'+row['group']):
            stats = totals[group]
            stats['rows'] += 1
            stats['right'] += expected == chosen
            stats['available'] += expected != 4
            stats['shown'] += chosen != 4
            stats['wrong_when_missing'] += expected == 4 and chosen != 4
            stats['wrong_slot'] += expected != 4 and chosen != 4 and chosen != expected
            stats['missed'] += expected != 4 and chosen == 4
            stats['right_value'] += chosen != 4 and chosen == expected and slots[chosen][2] == row['answer']
    return dict(totals)


def overlap(seen, questions):
    keys = {tuple(words(text)) for text in seen}
    if any(tuple(words(row['question'])) in keys for row in questions):
        raise ValueError('Training question in evaluation')


def evaluate(folder, audit, source, held, signature, previous, current, output):
    if output.exists() or digest(held/'manifest.json') != signature:
        raise ValueError('Output exists or different panel')
    info = read(held/'manifest.json')
    if (digest(source) != info['source'] or digest(audit) != info['audit']
            or digest(folder/'reserved.json') != info['original']
            or digest(held/'questions.json') != info['questions']
            or any(Path(n).name != n or digest(Path(__file__).with_name(n)) != v
                   for n, v in info['code'].items())):
        raise ValueError('Changed question inputs')
    guard = Guard(output.parent)
    guard.wait()
    torch.set_num_threads(1)
    original = verified(folder, audit, 'reserved')
    questions = panel(read(source), original)
    if questions != read(held/'questions.json'):
        raise ValueError('Could not reproduce cases')
    overlap([r['messages'][1]['content'] for r in read(folder/'practice.json')], questions)
    settings = read(Path(current[0])/'settings.json')
    path = Path(current[0])/'wording.json'
    if (settings['recipe'] != digest(Path(__file__).with_name('reader_fit.py'))
            or settings['wording'] != digest(path) or previous[1] == current[1]):
        raise ValueError('Wrong training inputs')
    overlap(read(path), questions)
    data = [(r['question'], *original[0][r['index']][1:]) for r in questions]
    trials = []
    for directory, sha in (previous, current):
        guard.wait()
        model, vocab = frozen(Path(directory), sha, audit)
        choices = predict(model, encode(data, vocab))
        counts = inspect(questions, original[0], choices)
        trials.append(dict(report=sha, counts=counts, choices=choices))
        print(counts['all'])
    write(output, dict(question_manifest=signature, trials=trials, code=digest(Path(__file__))))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('folder', 'audit', 'source', 'held', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--signature', required=True)
    for name in ('--previous', '--current'):
        parser.add_argument(name, nargs=2, required=True, metavar=('RUN', 'SIGNATURE'))
    evaluate(**vars(parser.parse_args()))
