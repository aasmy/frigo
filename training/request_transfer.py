"""Compare two frozen recipe classifiers on matched changes of intent."""
import argparse
import math
from collections import Counter
from pathlib import Path
import shutil

import numpy as np

from experiment import digest, read, write
from lessons import cards
from paired_requests import key, PARTITIONS
from request_baseline import decisions, fit, LANGS, report, scores
from request_shift import probe, prompts
from review import check_files

ROOT = Path(__file__).parent


def lines(name):
    for line in (ROOT/name).read_text('utf-8-sig').splitlines():
        if line and not line.startswith('#'):
            yield line.split('|')


def challenge():
    for index, (topic, pos, ar_pos, neg, ar_neg) in enumerate(lines('request_contrasts.txt')):
        if topic not in ('nutrition', 'shopping', 'other'):
            raise ValueError('Unexpected topic')
        yield dict(id=f'{index}-yes', intent='cooking_recipe', en=pos, ar=ar_pos)
        yield dict(id=f'{index}-no', intent=topic, en=neg, ar=ar_neg)


def extra():
    foods = {lang: [c for c in cards() if c['split'] == 'train' and c['lang'] == lang]
             for lang in LANGS}
    for index, (topic, en, ar) in enumerate(lines('request_patterns.txt')):
        # Use the same balanced rotation for each group of six patterns.
        for i, (a, b) in enumerate(zip(foods['en'], foods['ar'], strict=True)):
            if a['fdc'] != b['fdc']:
                raise ValueError('Different ingredients')
            if (index + i) % 3:
                continue
            yield dict(id=f'extra-{index}-{i}', en=en.format(**a), ar=ar.format(**b),
                       intent='cooking_recipe' if topic == 'recipe' else topic)


def reserve(rows, seen):
    for row in rows:
        for lang in LANGS:
            name = key(row[lang])
            if not name or name in seen:
                raise ValueError('Empty or repeated request')
            seen.add(name)


def consistency(rows):
    if not rows or len(rows) % 2:
        raise ValueError('Incomplete contrast')
    result = dict(groups=len(rows)//2, en=0, ar=0, both=0)
    for i in range(0, len(rows), 2):
        yes, no = rows[i:i+2]
        if (not yes['expected'] or no['expected'] or yes['id'] != f'{i//2}-yes'
                or no['id'] != f'{i//2}-no'):
            raise ValueError('Mismatched contrast')
        correct = []
        for lang in LANGS:
            hit = yes[lang] and not no[lang]
            result[lang] += hit
            correct.append(hit)
        result['both'] += all(correct)
    return result


def compare(sets, params):
    outputs, metrics = {}, {}
    for name, rows in sets.items():
        results = decisions(rows, scores(rows, params['vocab'], np.array(params['weights'])),
                            params['threshold'])
        outputs[name] = results
        metrics[name] = probe(results) if name == 'regression' else report(results)
    metrics['matched'] = consistency(outputs['contrast'])
    return outputs, metrics


def reproduced(current, saved):
    if len(current) != len(saved):
        return False
    return all(a.keys() == b.keys() and all(
        math.isclose(a[k], b[k], rel_tol=0, abs_tol=1e-12) if k.startswith('score_')
        else a[k] == b[k] for k in a) for a, b in zip(current, saved, strict=True))


def run(source, baseline, out):
    check_files(baseline)
    if read(baseline/'result.json')['source'] != digest(source/'manifest.json'):
        raise ValueError('Wrong source')
    for name, sha in read(source/'manifest.json')['files'].items():
        if Path(name).name != name or digest(source/name) != sha:
            raise ValueError('Changed source')
    for name in ('request_baseline.py', 'boundaries.py', 'paired_requests.py'):
        if digest(ROOT/name) != digest(baseline/name):
            raise ValueError('Different feature implementation')
    splits = {split: read(source/(split+'.json')) for split in PARTITIONS}
    seen = set()
    for rows in splits.values():
        reserve(rows, seen)
    train = splits.pop('train')
    splits.update(regression=list(prompts(seen)), contrast=list(challenge()))
    reserve(splits['regression'], seen)
    reserve(splits['contrast'], seen)
    additions = list(extra())
    reserve(additions, seen)
    original = read(baseline/'coefficients.json')
    vocab, weights = fit(train+additions)
    revised = dict(vocab=vocab, weights=weights.tolist(), threshold=original['threshold'])
    predictions, metrics = {}, {}
    for label, params in [('baseline', original), ('revised', revised)]:
        predictions[label], metrics[label] = compare(splits, params)
    if not reproduced(predictions['baseline']['test'], read(baseline/'decisions.json')):
        raise ValueError('Could not reproduce original test predictions')
    out.mkdir(parents=True, exist_ok=False)
    write(out/'coefficients.json', revised)
    write(out/'decisions.json', predictions)
    summary = dict(source=digest(source/'manifest.json'), baseline=digest(baseline/'hashes.json'),
                   original=len(train), additions=dict(Counter(r['intent'] for r in additions)),
                   threshold=original['threshold'], features=len(vocab), metrics=metrics)
    write(out/'result.json', summary)
    write(out/'additional_train.json', additions)
    for name in ('LICENSE', 'CITATION.cff', 'sources.json'):
        shutil.copyfile(baseline/name, out/name)
    for name in ('request_transfer.py', 'request_baseline.py', 'request_shift.py', 'paired_requests.py',
                 'request_contrasts.txt', 'request_checks.txt', 'request_patterns.txt',
                 'lesson_cards.txt', 'lessons.py', 'boundaries.py', 'dialogues.py'):
        shutil.copyfile(ROOT/name, out/name)
    write(out/'hashes.json', {p.name: digest(p) for p in sorted(out.iterdir())})
    print(summary)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('source', 'baseline', 'out'):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    run(args.source, args.baseline, args.out)
