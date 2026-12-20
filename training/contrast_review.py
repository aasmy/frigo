"""Compare two locked predictors and verified lookup with the same prompt pairs."""
import argparse
from collections import Counter
from pathlib import Path

import torch

from contrast_panel import examine
from experiment import digest, read, write
from field_selector import encode, predict, verified
from focused_fit import Guard
from measurement_audit import database
from reader_compare import inspect, overlap
from record_lookup import lookup
from request_fit import infer
from request_review import materialize, restore
from selector_review import frozen


def pairs(rows, items, choices):
    if len(choices) != len(rows):
        raise ValueError('Missing decisions')
    keys = {(q['group'], q['index']): i for i, q in enumerate(rows)}
    if len(keys) != len(rows):
        raise ValueError('Repeated case')
    totals = {k: Counter() for k in ('all', 'en', 'ar')}
    for i, q in enumerate(rows):
        if q['group'].endswith('_blocked') or q['target'] == 4:
            continue
        j = keys[(q['group']+'_blocked', q['index'])]
        if rows[j]['target'] != 4:
            raise ValueError('Invalid partner')
        for group in ('all', ('en', 'ar')[items[q['index']][1]]):
            result = totals[group]
            result['visible_pairs'] += 1
            result['both_right'] += choices[i] == q['target'] and choices[j] == 4
            result['copied_across_change'] += choices[i] == choices[j] != 4
    return totals


def restored_stats(stats):
    return dict(stats, edit_counts={int(k): v for k, v in stats['edit_counts'].items()})


def evaluate(archive, folder, audit, previous, current, early, late, output):
    if output.exists():
        raise ValueError('Choose an unused report')
    guard = Guard(output.parent)
    guard.wait()
    torch.set_num_threads(1)
    old, new = Path(previous[0]), Path(current[0])
    first, vocab = frozen(old, previous[1], audit)
    second, dictionary = restore(new, current[1], audit)
    evidence = Path(late[1])/'contrast.json'
    if digest(evidence) != late[2]:
        raise ValueError('Unknown contrast report')
    locked = read(evidence)
    if (locked['code'] != digest(Path(__file__).with_name('contrast_panel.py'))
            or locked['wording'] != digest(old/'wording.json')
            or locked['requests'] != digest(new/'requests.json')
            or locked['previous'] != digest(Path(early[1])/'questions.json')):
        raise ValueError('Unexpected exclusions')
    original = verified(folder, audit, 'reserved')
    rows = read(folder/'reserved.json')
    names, facts = database(archive)
    excluded = read(old/'wording.json') + list(read(new/'requests.json'))
    excluded += [r['messages'][1]['content'] for r in read(folder/'practice.json')]
    tests = {}
    for key, (source, directory, signature) in [
            ('prior', early), ('contrast', [*late[:2], locked['manifest']])]:
        guard.wait()
        questions = materialize(folder, audit, Path(source), Path(directory), signature, original)
        overlap(excluded, questions)
        if key == 'contrast' and examine(read(Path(source)), original, excluded) != restored_stats(locked['stats']):
            raise ValueError('Unexpected contrasts')
        excluded.extend(r['question'] for r in questions)
        items = [(r['question'], *original[0][r['index']][1:]) for r in questions]
        checked = [lookup(r['question'], item, rows[r['index']]['messages'][0], names, facts)
                   for r, item in zip(questions, items, strict=True)]
        trials = dict(first=predict(first, encode(items, vocab)),
                      second=infer(second, items, dictionary), lookup=checked)
        for k in ('first', 'second'):
            trials[k+'_checked'] = [i if i == j else 4 for i, j in
                                    zip(trials[k], checked, strict=True)]
        tests[key] = {}
        for name, choices in trials.items():
            scores = inspect(questions, original[0], choices)
            matched = pairs(questions, original[0], choices) if key == 'contrast' else {}
            tests[key][name] = dict(scores=scores, pairs=matched, choices=choices)
            print(key, name, scores['all'], matched.get('all', ''))
    files = ('contrast_review.py', 'request_review.py', 'reader_compare.py', 'record_lookup.py',
             'source_check.py', 'measurement_cards.py')
    write(output, dict(reports=[previous[1], current[1]], prior=early[2], contrast=late[2],
                       archive=digest(archive), results=tests,
                       code={k: digest(Path(__file__).with_name(k)) for k in files}))
    print(digest(output))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('archive', 'folder', 'audit', 'output'):
        parser.add_argument(name, type=Path)
    for name in ('--previous', '--current'):
        parser.add_argument(name, nargs=2, required=True, metavar=('RUN', 'SHA'))
    for name in ('--early', '--late'):
        parser.add_argument(name, nargs=3, required=True, metavar=('SOURCE', 'PANEL', 'SHA'))
    evaluate(**vars(parser.parse_args()))
