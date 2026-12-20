"""Check complete replies with both authored and generated clarification history."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path

import torch

from answer_fields import contains, fold, numbers
from experiment import digest, read, write
from focused_fit import Guard
from incremental import reply
from market_fit import split
from posttrain import atomic
from decoder import LanguageModel, Shape
from review import check_files
from safetensors.torch import load_file
from tokenizers import Tokenizer
from reply_course import readers, templates
from reply_fit import BASE, CHECKED, reviewed
from response_checks import degenerate

SOURCES = ('reply_review.py', 'reply_fit.py', 'incremental.py', 'decoder.py',
           'review.py', 'answer_fields.py', 'response_checks.py', 'focused_fit.py')


def expected(row, original, parser, patterns):
    kind = row['topic']
    task, value, missing, _, _ = parser(original['messages'])
    ar = parser.ar
    fields = dict(item=value)
    if kind == 'clarify':
        _, entries = parser.parse(['weight'], original['messages'][-3]['content'])
        fields = dict(a=entries['a'], b=entries['b'])
        label = 'clarify'
    elif task == 'weight':
        _, subject = parser.parse(['ask_weight'], original['messages'][-1]['content'])
        fields = dict(item=subject['target'])
        label = 'missing' if missing else 'weight'
        if not missing:
            fields['amount'] = value
    else:
        label = task
    phrases = [pair[ar].format(**fields) for pair in patterns[label]]
    if row['answer'] not in phrases:
        raise ValueError('Unverified expected answer')
    return phrases, fields, label


def measure(target, fields, label, phrases, prompt, generated):
    text, ended, _ = generated
    clean = fold(text)
    quantities = numbers(text)
    return dict(ended=ended, exact=ended and text == target,
                pattern_match=ended and clean in {fold(p) for p in phrases},
                all_names=all(contains(clean, v) for k, v in fields.items() if k != 'amount'),
                visible=label == 'weight', same_amount=label == 'weight' and quantities == numbers(target),
                missing=label == 'missing', digits_when_missing=label == 'missing' and bool(quantities),
                unexpected_digits=bool(quantities - numbers(target)),
                empty_or_loop=degenerate(text, prompt))


def follow_up(row, last):
    if row['topic'] != 'resolve' or row['messages'][-2]['role'] != 'assistant':
        raise ValueError('Wrong follow-up')
    if not last or last['topic'] != 'clarify' or last['evidence'] != row['evidence']:
        raise ValueError('Unrelated preceding turn')
    messages = row['messages'].copy()
    messages[-2] = dict(role='assistant', content=last['text'])
    return messages


def review(args):
    if args.out.exists():
        raise ValueError('Use an unused output folder')
    screen, meta = reviewed(args.sentences, args.review, digest(args.vocab))
    if (digest(args.audit) != screen['audit']
            or digest(args.course/'manifest.json') != read(args.audit)['source']):
        raise ValueError('Different kitchen notes')
    settings = read(args.run/'settings.json')
    if (settings['course'] != BASE or settings.get('supplement') not in (None, CHECKED)
            or not read(args.run/'metrics.json')['improved']):
        raise ValueError('Unexpected candidate')
    part = args.part
    chosen = screen['generation'][part]
    source = split(args.course, read(args.course/'manifest.json'), part)
    rows = [r for r in split(args.sentences, meta, part) if r['record'] in chosen]
    if len(rows) != 160:
        raise ValueError('Incomplete selection')
    parsers = readers(part)
    _, patterns = templates()
    guard = Guard(args.out)
    guard.wait()
    check_files(args.run)
    if (settings['base']['tokenizer.json'] != digest(args.vocab)
            or any(digest(args.run/k) != digest(Path(__file__).with_name(k))
                   for k in ('decoder.py', 'posttrain.py'))):
        raise ValueError('Changed vocabulary or decoder')
    torch.set_num_threads(1)
    tok = Tokenizer.from_file(str(args.vocab))
    with torch.device('meta'):
        model = LanguageModel(Shape()).eval()
    model.load_state_dict(load_file(str(args.run/'candidate.safetensors')), assign=True)
    model.requires_grad_(False)
    args.out.mkdir()
    write(args.out/'inputs.json', dict(fit=digest(args.run/'hashes.json'), review=CHECKED,
          split=part, records=chosen, code={name: digest(Path(__file__).with_name(name))
                                            for name in SOURCES}))
    stats = defaultdict(Counter)
    answers = []
    for row in rows:
        lang, index = row['lang'], row['evidence']
        phrases, fields, label = expected(row, source[index], parsers[int(lang == 'ar')], patterns)
        turns = [(row['topic'], row['messages'])]
        if row['topic'] == 'resolve':
            turns.append(('generated_history', follow_up(row, answers[-1])))
        for topic, messages in turns:
            guard.wait()
            answer = reply(model, tok, messages)
            checks = measure(row['answer'], fields, label, phrases, messages[-1]['content'], answer)
            for key in (topic, lang+'-'+topic, *(['all', lang] if topic != 'generated_history' else [])):
                stats[key].update(checks)
                stats[key]['rows'] += 1
            answers.append(dict(topic=topic, lang=lang, evidence=index, text=answer[0],
                                budget=answer[2], checks=checks))
            if len(answers) % 16 == 0:
                atomic(args.out/'answers.json', answers)
                print(len(answers), flush=True)
    atomic(args.out/'answers.json', answers)
    write(args.out/'report.json', dict(inputs=digest(args.out/'inputs.json'),
          outputs=digest(args.out/'answers.json'), stats=dict(stats)))
    print(stats['all'], stats['generated_history'], digest(args.out/'report.json'))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'vocab', 'audit', 'sentences', 'review', 'run', 'out'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--part', choices=['development', 'test'], default='development')
    review(parser.parse_args())
