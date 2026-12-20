"""Test frozen extractive heads on complete paired conversations."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path

from safetensors.torch import load_file
from tokenizers import Tokenizer
import torch

from answer_fields import fold, numbers
from answer_spans import prepare
from decoder import LanguageModel, Shape
from experiment import digest, read, write
from focused_fit import Guard
from posttrain import load_course, verify_base
from revision_check import cases, verify
from seal_turns import conversations, exclude
from span_fit import FILES, SpanHead, extract, predict


def panel(source, directory, signature, course, vocabulary, earlier):
    manifest = directory/'manifest.json'
    if digest(manifest) != signature:
        raise ValueError('Different evaluation panel')
    info = read(manifest)
    if (info['purpose'] != 'evaluation only' or digest(source) != info['source']
            or digest(directory/'cases.json') != info['cases']
            or digest(vocabulary) != info['vocabulary'] or course not in info['courses']
            or any(Path(k).name != k or digest(Path(__file__).with_name(k)) != v
                   for k, v in info['code'].items())):
        raise ValueError('Changed inputs')
    rows = conversations(source.read_text(encoding='utf-8-sig').splitlines())
    if rows != read(directory/'cases.json'):
        raise ValueError('Different conversation reconstruction')
    exclude(rows, earlier)
    return rows


def restore(args, course):
    if digest(args.run/'report.json') != args.report:
        raise ValueError('Different fit')
    report = read(args.run/'report.json')
    cfg = read(args.run/'settings.json')
    if (digest(args.run/'settings.json') != report['settings']
            or digest(args.audit) != cfg['audit'] or read(args.audit)['course'] != course
            or cfg['code'] != {k: digest(Path(__file__).with_name(k)) for k in FILES}
            or cfg['base'] != verify_base(args, read(args.course/'manifest.json'))):
        raise ValueError('Changed inputs or weights')
    heads = []
    for kind, trial in zip(('tokens', 'context'), report['trials'], strict=True):
        path = args.run/(kind+'.safetensors')
        if trial['kind'] != kind or digest(path) != trial['weights']:
            raise ValueError('Wrong head')
        head = SpanHead()
        head.load_state_dict(load_file(str(path)))
        heads.append(head.eval())
    return heads, cfg['held']


def score(rows, data, outputs, seen):
    counts = defaultdict(Counter)
    pairs = defaultdict(dict)
    for row, example, text in zip(rows, data, outputs, strict=True):
        candidates = {fold(s[2]) for s in example['options']}
        target = fold(row['answer'])
        right = target == fold(text)
        group = example['group']
        missing = row.get('missing', row['topic'] == 'weight' and row['side'] == 1)
        if text not in {s[2] for s in example['options']}:
            raise ValueError('Answer outside the prompt')
        for key in ('all', group, 'new' if target not in seen else 'seen'):
            stats = counts[key]
            stats['rows'] += 1
            stats['reachable'] += target in candidates
            stats['literal'] += text == row['answer']
            stats['correct'] += right
            stats['missing'] += missing
            stats['missing_correct'] += missing and right
            stats['digits_when_missing'] += missing and bool(numbers(text))
        entry = pairs[group, example['record']]
        if row['side'] in entry:
            raise ValueError('Duplicate side')
        entry[row['side']] = fold(text), right
    for (group, _), answers in pairs.items():
        if set(answers) != {0, 1}:
            raise ValueError('Unpaired change')
        (a, x), (b, y) = answers[0], answers[1]
        for key in ('all', group):
            counts[key]['pairs'] += 1
            counts[key]['both'] += x and y
            counts[key]['identical'] += a == b
    return dict(counts)


def evaluate(args):
    if args.output.exists():
        raise ValueError('Use a new output file')
    torch.set_num_threads(1)
    guard = Guard(args.output.parent)
    guard.wait()
    course = digest(args.course/'manifest.json')
    data, _ = load_course(args.course)
    heads, held = restore(args, course)
    training = [r for r in data['train'] if r.get('source') == 'notebook' and r['record'] not in held]
    seen = {fold(r['answer']) for r in training}
    vocab = args.own/'tokenizer.json'
    regression = list(cases())
    verify(regression, data.values())
    private = panel(args.source, args.panel, args.signature, course, vocab,
                    [r for part in data.values() for r in part])
    tok = Tokenizer.from_file(str(vocab))
    base = LanguageModel(Shape()).eval().requires_grad_(False)
    base.load_state_dict(load_file(str(args.own/'best.safetensors')))
    content = {}
    for label, rows in [('regression', regression), ('private', private)]:
        normalized = [dict(r, record=r.get('pair', r.get('kitchen'))) for r in rows]
        examples = list(prepare(normalized, tok))
        features = []
        for start in range(0, len(rows), 6):
            guard.wait()
            features.extend(extract(base, examples[start:start+6]))
        trials = {}
        for i, name in enumerate(('tokens', 'context')):
            answers = predict(heads[i], examples, features, list(range(len(rows))), i)
            stats = score(rows, examples, answers, seen)
            print(label, name, stats['all'])
            trials[name] = dict(answers=answers, stats=stats)
        content[label] = trials
    write(args.output, dict(report=args.report, panel=args.signature, results=content,
          code={k: digest(Path(__file__).with_name(k)) for k in
                ('span_review.py', 'revision_check.py', 'seal_turns.py', 'answer_fields.py')}))
    print(digest(args.output))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'own', 'audit', 'run', 'source', 'panel', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--signature', required=True)
    parser.add_argument('--report', required=True)
    evaluate(parser.parse_args())
