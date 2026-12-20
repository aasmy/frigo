"""Score frozen readers on near names, reversals and corrected amounts."""
import argparse
from pathlib import Path

import torch
from tokenizers import Tokenizer

from answer_fields import fold
from experiment import digest, read, write
from focused_fit import Guard
from market_check import user_turns
from market_fit import encode, split, verify
from market_reader import predict
from market_review import regression, restore, score_edits
from seal_turns import conversations


def check(source, panel, signature, vocab):
    manifest = panel/'manifest.json'
    if digest(manifest) != signature:
        raise ValueError('Changed panel')
    info = read(manifest)
    if (info['purpose'] != 'evaluation only' or digest(source) != info['source']
            or digest(vocab) != info['vocabulary'] or digest(panel/'cases.json') != info['cases']
            or any(Path(k).name != k or digest(Path(__file__).with_name(k)) != v
                   for k, v in info['code'].items())):
        raise ValueError('Changed inputs')
    rows = conversations(source.read_text(encoding='utf-8-sig').splitlines())
    if rows != read(panel/'cases.json'):
        raise ValueError('Different reconstruction')
    return rows


def run(args):
    if args.output.exists():
        raise ValueError('Use a new report')
    torch.set_num_threads(1)
    guard = Guard(args.output.parent)
    guard.wait()
    meta = verify(args)
    heads = restore(args.run, args.report, args.signature)
    rows = check(args.source, args.panel, args.seal, args.vocab)
    users = {t for row in rows for t in user_turns(row)}
    seen = {}
    for part in meta['splits']:
        prior = split(args.course, meta, part)
        if any(users.intersection(user_turns(r)) for r in prior):
            raise ValueError('Repeated course turn')
        if part == 'train':
            for key in heads:
                seen[key] = {fold(r['answer']) for r in prior if r['record'] < int(key)}
    for _, prior in regression(args.earlier, read(args.audit)):
        if any(users.intersection(user_turns(r)) for r in prior):
            raise ValueError('Repeated evaluation turn')
    data = encode(rows, Tokenizer.from_file(str(args.vocab)), guard)
    results = {}
    for key, head in heads.items():
        answers = predict(head, data)
        counts = score_edits(rows, data, answers, seen[key])
        results[key] = dict(answers=answers, stats=counts)
        print(key, counts['all'])
    write(args.output, dict(report=args.report, seal=args.seal, audit=args.signature,
                            turns=len(users), results=results,
                            code={f: digest(Path(__file__).with_name(f)) for f in
                                  ('stress_review.py', 'market_review.py', 'span_review.py')}))
    print(digest(args.output))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'vocab', 'audit', 'run', 'earlier', 'source', 'panel', 'output'):
        parser.add_argument(name, type=Path)
    for name in ('signature', 'report', 'seal'):
        parser.add_argument('--'+name, required=True)
    run(parser.parse_args())
