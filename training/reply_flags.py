"""Audit generated shopping replies against only the visible user ledger."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path
import re

from answer_fields import fold, numbers
from experiment import digest, read, write
from market_fit import split
from reply_fit import CHECKED
from reply_review import SOURCES

# These examples supply only a fictional household record, no outside reference.
CLAIM = re.compile(r'\b(?:usda|fdc|survey|database|study|research|according to (?:a|the) report)\b'
                   r'|دراس[هة]|مسح غذائي|قاعد[هة] بيانات|حسب الابحاث')
OTHER_UNIT = re.compile(r'\b(?:kcal|calories?|kj|mg|ml|kilograms?|kg|oz|cups?|tbsp|tsp)\b|'
                        r'سعر[هة]|حرير[هة]|ملغ|كيلو|ملاعق|ملعق[هة]')
ACTION = re.compile(r'\b(?:bake|roast|mash|peel|fry|simmer|sauté|chop|dice|whisk|boil)\b|'
                    r'\b(?:اقلي|اشوي|اطبخ|قطع|حمصها|اخبز|اهرسي|اغلي|اخلط)\b')


def flags(messages, expected, actual):
    user = ' '.join(m['content'] for m in messages if m['role'] == 'user')
    given = numbers(user)
    answer = numbers(actual)
    wanted = numbers(expected)
    surplus = answer - wanted
    text = fold(actual)
    return dict(
        outside_source=bool(CLAIM.search(text) and not CLAIM.search(fold(user))),
        foreign_unit=bool(OTHER_UNIT.search(text)),
        cooking_verb=bool(ACTION.search(text)),
        wrong_ledger_number=bool((set(surplus) - set(wanted)) & set(given)),
        new_number=bool(set(answer) - set(given)),
        repeated_number=any(answer[k] > 1 for k in answer),
        missing_requested_number=bool(wanted - answer),
    )


def audit(rows, records):
    stats = defaultdict(Counter)
    warnings = []
    stream = [(row, topic) for row in rows for topic in
              (('resolve', 'generated_history') if row['topic'] == 'resolve' else (row['topic'],))]
    for i, ((row, topic), item) in enumerate(zip(stream, records, strict=True)):
        if (item['lang'], item['topic'], item['evidence']) != (row['lang'], topic, row['evidence']):
            raise ValueError('Conversation mismatch')
        checks = flags(row['messages'], row['answer'], item['text'])
        if any(checks.values()):
            warnings.append(dict(index=i, flags=[k for k, v in checks.items() if v]))
        for key in ([topic] if topic == 'generated_history' else ['all', row['lang'], topic]):
            stats[key].update(checks)
            stats[key]['rows'] += 1
            stats[key]['flagged'] += any(checks.values())
    return dict(stats=dict(stats), warnings=warnings)


def run(args):
    if (args.output.exists() or digest(args.review) != CHECKED
            or digest(args.run/'report.json') != args.report):
        raise ValueError('Unverified review or existing output')
    check = read(args.review)
    summary = read(args.run/'report.json')
    info = read(args.run/'inputs.json')
    part = info['split']
    if (digest(args.sentences/'manifest.json') != check['source'] or info['review'] != CHECKED
            or digest(args.run/'inputs.json') != summary['inputs']
            or digest(args.run/'answers.json') != summary['outputs']
            or info['records'] != check['generation'][part]
            or info['code'] != {f: digest(Path(__file__).with_name(f)) for f in SOURCES}):
        raise ValueError('Changed generation inputs')
    rows = split(args.sentences, read(args.sentences/'manifest.json'), part)
    result = audit([r for r in rows if r['record'] in info['records']], read(args.run/'answers.json'))
    write(args.output, dict(report=args.report, review=CHECKED, code=digest(Path(__file__)), **result))
    print(result['stats']['all'], result['stats']['generated_history'], digest(args.output))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('sentences', 'review', 'run', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--report', required=True)
    run(parser.parse_args())
