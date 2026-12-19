"""Train on food descriptions. Keep variants of the same food in one fold."""
import re
import sys
from collections import defaultdict

from sklearn.model_selection import GroupKFold

from foods import DIGEST, FOUNDATION, records
from linear import evaluate, export, fit, predict, words

GROUPS = {
    'dairy': [1], 'meat': [5, 7, 10, 13, 15, 17], 'grains': [8, 20],
    'produce': [9, 11], 'bakery': [18], 'snacks': [19, 23],
    'pantry': [2, 4, 6, 12, 16], 'drinks': [14],
}


def foods(path, market=False):
    pairs = defaultdict(set)
    for row in records(path, 'food', FOUNDATION if market else DIGEST):
        if market and row['data_type'] != 'market_acquisition':
            continue
        group = int(row['food_category_id'] or 0)
        category = next((k for k, ids in GROUPS.items() if group in ids), None)
        if not category:
            continue
        name = row['description'].lower()
        if group in (9, 11):
            if 'juice' in name:
                category = 'drinks'
            elif any(w in name for w in ('canned', 'dried', 'frozen', 'dehydrated', 'pickled')):
                continue
        if 'substitute' in name:
            continue
        # Shorten long analytic descriptions to the food and its first qualifier.
        title = name if market else ','.join(name.split(',')[:2])
        for label in ([title] if market else [title, title.split(',')[0]]):
            key = ' '.join(words(re.sub(r'\([^)]*\)', '', label)))
            if len(key) >= 3:
                pairs[key].add(category)
    return sorted((name, next(iter(labels))) for name, labels in pairs.items() if len(labels) == 1)


if __name__ == '__main__':
    rows = foods(sys.argv[1])
    groups = [text.split()[0].rstrip('s') for text, _ in rows]
    def sample(ids):
        return [rows[i] for i in ids]

    checks = []
    for dev, val in GroupKFold(5).split(rows, groups=groups):
        model = fit(sample(dev), minimum=1)
        for text, label in sample(val):
            predicted, score = predict(model, text)
            checks.append((score, label == predicted))
    for threshold in (.85, .90, .92, .94, .96, .98):
        decisions = [correct for score, correct in checks if score >= threshold]
        precision = sum(decisions) / max(1, len(decisions))
        print('validation', threshold, len(decisions), precision)
        if precision >= .94 and len(decisions) >= 100:
            break
    else:
        raise SystemExit('Insufficient validation evidence')
    model = fit(rows, minimum=1)
    model['threshold'] = threshold
    seen = {title for title, _ in rows}
    test = [(name, label) for name, label in foods(sys.argv[2], market=True) if name not in seen]
    result = evaluate(model, test, threshold)
    print('train', len(rows), 'threshold', threshold, 'market', result)
    if result['precision'] < .90 or result['coverage'] < .1:
        raise SystemExit('Below the minimum quality for category suggestions')
    export(model, 'categories')
    for name in ['parsnips', 'mozzarella', 'kohlrabi', 'asparagus', 'brussels sprouts',
                 'artichokes', 'sardines', 'sherbet', 'papayas', 'walnuts', 'kiwifruit',
                 'cherries', 'cranberries', 'broccoli', 'fennel', 'radishes', 'tahini']:
        print(name, predict(model, name))
