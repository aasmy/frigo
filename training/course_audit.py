"""Measure supervised exposure, response repetition and evaluation overlap."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path

from boundaries import normalize
from experiment import digest, write


def summary(records):
    answers = Counter(record['answer'] for record in records)
    return dict(rows=len(records), unique_answers=len(answers),
                unique_questions=len({r['users'][-1] for r in records}),
                max_frequency=max(answers.values()),
                top_ten_rows=sum(count for _, count in answers.most_common(10)),
                prompt_tokens=sum(r['prompt'] for r in records),
                target_tokens=sum(r['target'] for r in records),
                history=sum(len(r['users']) > 1 for r in records),
                two_or_more_priors=sum(len(r['users']) >= 3 for r in records))


def record(row, encoded):
    tokens, labels = encoded
    target = sum(label != -100 for label in labels)
    if not 1 < target < len(tokens) or labels != [-100]*(len(tokens)-target)+tokens[-target:]:
        raise ValueError('Unexpected loss mask')
    messages = row['messages']
    if ([m['role'] for m in messages] !=
            ['system']+['user', 'assistant']*((len(messages)-2)//2)+['user']):
        raise ValueError('Malformed dialogue')
    return dict(users=[normalize(m['content']) for m in messages if m['role'] == 'user'],
                answer=normalize(row['answer']), prompt=len(tokens)-target, target=target,
                source=row.get('source', 'local'), topic=row['topic'], lang=row['lang'])


def overlap(train, cases):
    targets = {r['answer'] for r in train}
    questions = {r['users'][-1] for r in train}
    every = {q for r in train for q in r['users']}
    priors = every - questions
    counts = Counter()
    repeated = Counter()
    for row in cases:
        q = normalize(row['messages'][-1]['content'])
        counts['rows'] += 1
        counts['same_final_question'] += q in questions
        counts['question_in_prior_only'] += q in priors
        if row['answer']:
            counts['with_reference'] += 1
            if normalize(row['answer']) in targets:
                repeated[row['topic']] += 1
    return dict(counts, familiar_references=sum(repeated.values()), by_topic=dict(repeated))


def analyze(rows, encode):
    result = {}
    for lang in ('en', 'ar'):
        train = [record(r, encode(r)) for r in rows['train'] if r['lang'] == lang]
        groups = defaultdict(list)
        for r in train:
            groups[r['source']].append(r)
        held = {k: overlap(train, [r for r in rows[k] if r['lang'] == lang])
                for k in ('validation', 'test', 'blind')}
        result[lang] = dict(total=summary(train), sources={k: summary(v) for k, v in groups.items()},
                            held=held)
    if sum(r['total']['rows'] for r in result.values()) != len(rows['train']):
        raise ValueError('Unexpected training language')
    return result


def audit(course, vocabulary):
    from posttrain import encode_turn, load_course
    from tokenizers import Tokenizer

    rows, manifest = load_course(course)
    if manifest['vocabulary'] != digest(vocabulary):
        raise ValueError('Wrong tokenizer')
    for name in ('posttrain.py', 'boundaries.py'):
        if digest(Path(__file__).with_name(name)) != manifest['files'][name]:
            raise ValueError('Different course implementation')
    tok = Tokenizer.from_file(str(vocabulary))
    return dict(course=digest(course/'manifest.json'), implementation=digest(Path(__file__)),
                vocabulary=digest(vocabulary), training=analyze(rows, lambda r: encode_turn(tok, r, True)))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'vocabulary', 'output'):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    if args.output.exists():
        parser.error('Use a new report path')
    write(args.output, audit(args.course, args.vocabulary))
