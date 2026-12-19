"""Freeze privately authored paired conversations before any inference."""
import argparse
from collections import Counter
from pathlib import Path

from tokenizers import Tokenizer

from answer_fields import fold, numbers
from dialogues import example
from experiment import digest, read, write
from posttrain import encode_turn, load_course

UNKNOWN = {'en': 'unknown', 'ar': 'غير معروف'}


def conversations(lines):
    rows = []
    seen = set()
    for i, line in enumerate(lines):
        topic, lang, opening, a, b, question, left, right = line.split('|')
        if (topic not in ('choice', 'stock', 'weight') or lang != ('en', 'ar')[i % 2]
                or (i % 2 and rows[-1]['topic'] != topic)
                or fold(a) == fold(b) or fold(left) == fold(right)
                or any(not v.strip() for v in line.split('|'))):
            raise ValueError('Invalid paired history')
        for value in (opening, a, b, question):
            if fold(value) in seen:
                raise ValueError('Repeated utterance')
            seen.add(fold(value))
        for side, (change, answer) in enumerate(((a, left), (b, right))):
            missing = answer == UNKNOWN[lang]
            if topic == 'weight':
                if not missing and (not answer.isdecimal() or fold(answer) not in numbers(change)):
                    raise ValueError('Unsupported weight')
            elif missing or fold(answer) not in fold(opening+' '+change):
                raise ValueError('Item absent from history')
            if lang == 'ar':
                peer = rows[-2]
                if missing != peer['missing'] or (topic == 'weight' and not missing
                                                  and fold(answer) != fold(peer['answer'])):
                    raise ValueError('Unequal weight evidence')
            ack = 'تمام.' if lang == 'ar' else 'Okay.'
            rows.append(example(lang, topic, question, answer, history=(opening, ack, change, ack),
                                pair=i//2, side=side, missing=missing))
    if not rows or len(rows) % 4:
        raise ValueError('Unpaired translations')
    return rows


def exclude(rows, prior):
    existing = {fold(m['content']) for r in prior for m in r['messages'] if m['role'] == 'user'}
    for row in rows:
        if any(fold(m['content']) in existing for m in row['messages'] if m['role'] == 'user'):
            raise ValueError('Earlier user turn repeated')


def seal(source, vocab, courses, folder):
    if folder.exists():
        raise ValueError('Use an unused location')
    rows = conversations(source.read_text(encoding='utf-8-sig').splitlines())
    sha = digest(vocab)
    tok = Tokenizer.from_file(str(vocab))
    lengths = [len(encode_turn(tok, r, True)[0]) for r in rows]
    inputs, familiar = [], {}
    for course in courses:
        data, meta = load_course(course)
        key = digest(course/'manifest.json')
        if key in inputs or meta['vocabulary'] != sha:
            raise ValueError('Repeated course or different vocabulary')
        exclude(rows, [r for split in data.values() for r in split])
        labels = {fold(r['answer']) for r in data['train']}
        familiar[key] = [i for i, r in enumerate(rows) if fold(r['answer']) in labels]
        inputs.append(key)
    folder.mkdir(parents=True, exist_ok=False)
    write(folder/'cases.json', rows)
    manifest = dict(source=digest(source), vocabulary=sha, courses=inputs, familiar=familiar,
                    cases=digest(folder/'cases.json'), longest=max(lengths), purpose='evaluation only',
                    code={name: digest(Path(__file__).with_name(name)) for name in
                          ('seal_turns.py', 'answer_fields.py', 'dialogues.py', 'posttrain.py')},
                    groups=dict(Counter(r['lang']+'-'+r['topic'] for r in rows)))
    write(folder/'manifest.json', manifest)
    print(manifest['groups'], 'longest', max(lengths), 'familiar', [len(v) for v in familiar.values()])
    print(digest(folder/'manifest.json'))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('source', 'vocab', 'folder'):
        parser.add_argument(name, type=Path)
    parser.add_argument('courses', type=Path, nargs='+')
    seal(**vars(parser.parse_args()))
