"""Compare both fixed reader budgets on test data and prior regression sets."""
import argparse
from pathlib import Path

import torch
from safetensors.torch import load_file
from tokenizers import Tokenizer

from answer_fields import fold
from experiment import digest, read, write
from focused_fit import Guard
from market_check import user_turns
from market_fit import SIZES, PASSES, code, encode, metrics, split, verify
from market_reader import Reader, predict
from revision_check import cases
from span_review import score


def restore(folder, report, signature):
    if digest(folder/'report.json') != report:
        raise ValueError('Unexpected fit')
    info = read(folder/'report.json')
    cfg = read(folder/'settings.json')
    if (digest(folder/'settings.json') != info['settings'] or cfg['code'] != code()
            or cfg['audit'] != signature or cfg['sizes'] != list(SIZES) or cfg['passes'] != PASSES):
        raise ValueError('Configuration mismatch')
    heads = {}
    for n, trial in zip(SIZES, info['trials'], strict=True):
        path = folder/f'reader-{n}.safetensors'
        if (n != trial['kitchens'] or digest(path) != trial['weights']
                or digest(folder/f'dev-{n}.json') != trial['answers']
                or [e['epoch'] for e in trial['history']] != list(range(1, PASSES+1))):
            raise ValueError('Incomplete or changed fit')
        head = Reader()
        head.load_state_dict(load_file(str(path)))
        heads[str(n)] = head.eval()
    return heads


def regression(root, audit):
    yield 'regression', list(cases())
    for group in ('fresh24', 'span-turns26'):
        key = group+'/cases.json'
        if digest(root/key) != audit['inputs'][key]:
            raise ValueError('Different evaluation cases')
        yield group, read(root/key)


def score_edits(rows, data, answers, seen):
    examples = [dict(options=[(0, 0, x) for x in names],
                     group=r['lang']+'-'+r['topic'], record=r.get('pair', r.get('kitchen')))
                for r, (_, names) in zip(rows, data, strict=True)]
    return score(rows, examples, answers, seen)


def run(args):
    if args.output.exists():
        raise ValueError('Use a new output file')
    torch.set_num_threads(1)
    guard = Guard(args.output.parent)
    guard.wait()
    manifest = verify(args)
    heads = restore(args.run, args.report, args.signature)
    tok = Tokenizer.from_file(str(args.vocab))
    train = split(args.course, manifest, 'train')
    seen = {key: {fold(r['answer']) for r in train if r['record'] < int(key)} for key in heads}
    protected = {t for r in train for t in user_turns(r)}
    del train
    groups = dict(regression(args.earlier, read(args.audit)))
    groups['test'] = split(args.course, manifest, 'test')
    results = {}
    for name, rows in groups.items():
        if any(protected.intersection(user_turns(r)) for r in rows):
            raise ValueError('Repeated training turn')
        data = encode(rows, tok, guard)
        trials = {}
        for key, head in heads.items():
            answers = predict(head, data)
            counts = (metrics(rows, answers) if name == 'test'
                      else score_edits(rows, data, answers, seen[key]))
            print(name, key, counts['all'])
            trials[key] = dict(answers=answers, stats=counts)
        results[name] = trials
    write(args.output, dict(report=args.report, source=args.signature, results=results,
                            code={f: digest(Path(__file__).with_name(f)) for f in
                                  ('market_review.py', 'span_review.py', 'revision_check.py')}))
    print(digest(args.output))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'vocab', 'audit', 'run', 'earlier', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--signature', required=True)
    parser.add_argument('--report', required=True)
    run(parser.parse_args())
