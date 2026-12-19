"""A CPU-only bilingual recipe request baseline. No application integration."""
import argparse
from collections import Counter
import math
from pathlib import Path
import shutil

import numpy as np

from experiment import digest, read, write
from paired_requests import key

LANGS = ('en', 'ar')
CUTOFFS = (-0.25, 0.0, 0.25)


def grams(text):
    padded = ' ' + key(text) + ' '
    return {padded[i:i+n] for n in (2, 3, 4, 5) for i in range(len(padded)-n+1)}


def vocabulary(texts):
    freq = Counter(g for text in texts for g in grams(text))
    return {g: 1 + math.log((len(texts)+1)/(df+1)) for g, df in sorted(freq.items()) if df >= 2}


def matrix(texts, vocab):
    features = {name: i for i, name in enumerate(vocab)}
    x = np.zeros((len(texts), len(vocab)), dtype=np.float64)
    for i, text in enumerate(texts):
        for g in grams(text):
            if g in features:
                x[i, features[g]] = vocab[g]
    lengths = np.linalg.norm(x, axis=1, keepdims=True)
    return x / np.maximum(1.0, lengths)


def fit(rows):
    texts = [r[lang] for r in rows for lang in LANGS]
    vocab = vocabulary(texts)
    if not vocab:
        raise ValueError('No features')
    x = matrix(texts, vocab)
    targets = np.array([1.0 if r['intent'] == 'cooking_recipe' else -1.0
                        for r in rows for _ in LANGS])
    weights = x.T @ np.linalg.solve(x @ x.T + np.eye(len(x)), targets)
    if not np.isfinite(weights).all():
        raise ArithmeticError('Invalid fit')
    return vocab, weights


def scores(rows, vocab, weights):
    return {lang: (matrix([r[lang] for r in rows], vocab) @ weights).tolist() for lang in LANGS}


def decisions(rows, predictions, threshold):
    output = []
    for row, en, ar in zip(rows, predictions['en'], predictions['ar'], strict=True):
        output.append(dict(id=row['id'], intent=row['intent'], expected=row['intent']=='cooking_recipe',
                           en=en > threshold, ar=ar > threshold, score_en=en, score_ar=ar))
    return output


def report(outputs):
    stats = dict(pairs=len(outputs), disagreement=sum(r['en'] != r['ar'] for r in outputs),
                 both_correct=sum(r['en'] == r['ar'] == r['expected'] for r in outputs))
    for lang in LANGS:
        tp = sum(r[lang] and r['expected'] for r in outputs)
        misses = sum(not r[lang] and r['expected'] for r in outputs)
        false = Counter(r['intent'] for r in outputs if r[lang] and not r['expected'])
        fp = sum(false.values())
        tn = len(outputs) - tp - misses - fp
        if not tp+misses or not tn+fp:
            raise ValueError('Both classes required')
        stats[lang] = dict(tp=tp, tn=tn, missed=misses, false_positive=fp, errors_by_intent=dict(false),
                           balanced_accuracy=(tp/(tp+misses) + tn/(tn+fp))/2)
    return stats


def choose(rows, predictions):
    def rank(t):
        data = report(decisions(rows, predictions, t))
        return (sum(data[lang]['balanced_accuracy'] for lang in LANGS),
                -sum(data[lang]['false_positive'] for lang in LANGS), -abs(t))
    return max(CUTOFFS, key=rank)


def run(source, out):
    meta = read(source/'manifest.json')
    for name, sha in meta['files'].items():
        if Path(name).name != name or digest(source/name) != sha:
            raise ValueError('Changed input')
    if any(digest(Path(__file__).with_name(n)) != meta['files'][n]
           for n in ('paired_requests.py', 'boundaries.py')):
        raise ValueError('Different normalization')
    train, dev = [read(source/(s+'.json')) for s in ('train', 'validation')]
    vocab, weights = fit(train)
    development = scores(dev, vocab, weights)
    threshold = choose(dev, development)
    summary = dict(source=digest(source/'manifest.json'), features=len(vocab), threshold=threshold,
                   validation=report(decisions(dev, development, threshold)))
    test = read(source/'test.json')
    held = decisions(test, scores(test, vocab, weights), threshold)
    summary['test'] = report(held)
    out.mkdir(parents=True, exist_ok=False)
    for name in ('LICENSE', 'CITATION.cff', 'sources.json', 'paired_requests.py', 'boundaries.py'):
        shutil.copyfile(source/name, out/name)
    shutil.copyfile(__file__, out/'request_baseline.py')
    write(out/'coefficients.json', dict(vocab=vocab, weights=weights.tolist(), threshold=threshold))
    write(out/'decisions.json', held)
    write(out/'result.json', summary)
    write(out/'hashes.json', {p.name: digest(p) for p in sorted(out.iterdir())})
    print(summary)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('source', type=Path)
    parser.add_argument('out', type=Path)
    args = parser.parse_args()
    run(args.source, args.out)
