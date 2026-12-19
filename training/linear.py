"""Train a sparse classifier and score exactly the integer weights shipped."""
import json
import math
import re
from pathlib import Path

from sklearn.feature_extraction.text import CountVectorizer
from sklearn.linear_model import LogisticRegression
from sklearn.preprocessing import normalize
from threadpoolctl import threadpool_limits


def words(text):
    text = text.lower().translate(str.maketrans('áéíóúüأإآ', 'aeiouuااا'))
    return re.findall('[a-zء-ي]+', re.sub('[ً-ْـٰ]', '', text))


def features(text):
    for word in words(text):
        yield '=' + word
        padded = '^' + word + '$'
        for size in (3, 4):
            for start in range(len(padded) - size + 1):
                yield padded[start:start + size]


def fit(rows, minimum=2):
    texts, labels = zip(*rows)
    vectorizer = CountVectorizer(analyzer=features, binary=True, min_df=minimum)
    x = normalize(vectorizer.fit_transform(texts))
    with threadpool_limits(limits=1):
        classifier = LogisticRegression(C=12, class_weight='balanced', max_iter=500)
        classifier.fit(x, labels)
    if classifier.n_iter_.max() >= 500:
        raise ValueError('Training did not converge')
    return {
        'labels': classifier.classes_.tolist(),
        'bias': (classifier.intercept_ * 100).round().astype(int).tolist(),
        'weights': dict(zip(vectorizer.get_feature_names_out(),
                            (classifier.coef_.T * 100).round().astype(int).tolist())),
    }


def predict(model, text):
    terms = set(features(text)) & model['weights'].keys()
    if not any(t.startswith('=') for t in terms):
        return None, 0
    logits = [b + sum(model['weights'][t][i] for t in terms) / math.sqrt(len(terms))
              for i, b in enumerate(model['bias'])]
    top = max(logits)
    return model['labels'][logits.index(top)], 1 / sum(math.exp((x-top)/100) for x in logits)


def evaluate(model, rows, threshold):
    correct = accepted = 0
    for text, expected in rows:
        label, score = predict(model, text)
        if score >= threshold:
            accepted += 1
            correct += label == expected
    return dict(total=len(rows), accepted=accepted, correct=correct,
                precision=round(correct / max(1, accepted), 4),
                coverage=round(accepted / len(rows), 4))


def export(model, name):
    path = Path(__file__).resolve().parents[1] / 'assets/data' / (name + '.json')
    path.write_bytes(json.dumps(model, ensure_ascii=False, separators=(',', ':'),
                                sort_keys=True).encode() + b'\n')
