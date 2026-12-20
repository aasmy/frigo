"""Compare two training budgets on the same checked shopping course."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path
import random

import torch
from safetensors.torch import save_file
from tokenizers import Tokenizer

from experiment import digest, read, write
from focused_fit import Guard
from market_check import CHECKS
from market_course import FILES, ROOT
from market_reader import Reader, batches, inputs, predict
from pretrain import now
from span_fit import marginal

SEED = 931
SIZES = (128, 1800)
PASSES = 8
SOURCES = ('market_fit.py', 'market_reader.py', 'span_fit.py', 'span_relations.py',
           'focused_fit.py', 'pretrain.py', 'experiment.py')


def code():
    return {f: digest(ROOT/f) for f in SOURCES}


def verify(args):
    if digest(args.audit) != args.signature:
        raise ValueError('Unknown audit')
    audit = read(args.audit)
    if (digest(args.vocab) != audit['vocabulary']
            or digest(args.course/'manifest.json') != audit['source']
            or audit['code'] != {f: digest(ROOT/f) for f in CHECKS}):
        raise ValueError('Changed inputs')
    manifest = read(args.course/'manifest.json')
    if manifest['files'] != {f: digest(ROOT/f) for f in FILES}:
        raise ValueError('Different course sources')
    return manifest


def split(course, manifest, key):
    path = course/(key+'.json')
    if digest(path) != manifest['splits'][key]['sha256']:
        raise ValueError('Changed records')
    return read(path)


def encode(rows, tok, guard):
    data = []
    for i, row in enumerate(rows):
        if i % 128 == 0:
            guard.wait()
        data.append(inputs(row['messages'], tok))
    return data


def metrics(rows, answers):
    stats = defaultdict(Counter)
    for i, (row, answer) in enumerate(zip(rows, answers, strict=True)):
        for key in ('all', row['lang'], row['lang']+'-'+row['topic']):
            counts = stats[key]
            counts['rows'] += 1
            correct = answer == row['answer']
            counts['exact'] += correct
            if row['missing']:
                counts['missing'] += 1
                counts['abstained'] += correct
                counts['digits_when_missing'] += any(c.isdigit() for c in answer)
            elif row['topic'] == 'weight':
                counts['visible'] += 1
                counts['visible_correct'] += correct
            if i % 2:
                peer = rows[i-1]
                if (peer['side'], row['side']) != (0, 1) or any(
                        peer[k] != row[k] for k in ('lang', 'record', 'topic')):
                    raise ValueError('Misaligned contrast')
                counts['pairs'] += 1
                counts['both'] += correct and answers[i-1] == peer['answer']
                counts['same'] += answer == answers[i-1]
    if len(rows) % 2:
        raise ValueError('Incomplete pairs')
    return dict(stats)


def fit(n, cfg, train, data, dev, held, folder, guard):
    rng = random.Random(cfg['seed'])
    torch.manual_seed(cfg['seed'])
    reader = Reader()
    optimizer = torch.optim.AdamW(reader.parameters(), lr=cfg['lr'], weight_decay=0.01)
    order = [i for i, row in enumerate(train) if row['record'] < n]
    if len(order) != n*12:
        raise ValueError('Incomplete kitchen sample')
    labels = [torch.tensor([text == row['answer'] for text in options])
              for row, (_, options) in zip(train, data, strict=True) if row['record'] < n]
    if sorted(order) != list(range(len(order))):
        raise ValueError('Unsorted training blocks')
    history = []
    for epoch in range(cfg['passes']):
        reader.train()
        rng.shuffle(order)
        total = 0.
        for group, tensors in batches(data, order, cfg['batch']):
            guard.wait()
            targets = torch.nn.utils.rnn.pad_sequence([labels[i] for i in group], batch_first=True)
            optimizer.zero_grad(set_to_none=True)
            loss = marginal(reader(*tensors), targets)
            loss.backward()
            torch.nn.utils.clip_grad_norm_(reader.parameters(), 1., error_if_nonfinite=True)
            optimizer.step()
            total += loss.item()*len(group)
        answers = predict(reader, held)
        scores = metrics(dev, answers)
        history.append(dict(epoch=epoch+1, loss=total/len(order), scores=scores, time=now()))
        write(folder/f'curve-{n}.json', history)
        print(n, epoch+1, round(history[-1]['loss'], 5), scores['all'], flush=True)
    output = folder/f'dev-{n}.json'
    weights = folder/f'reader-{n}.safetensors'
    write(output, answers)
    save_file(reader.state_dict(), str(weights))
    return dict(kitchens=n, history=history, answers=digest(output), weights=digest(weights))


def run(args):
    torch.set_num_threads(1)
    guard = Guard(args.output)
    guard.wait()
    if args.output.exists():
        raise ValueError('Use a new output location')
    meta = verify(args)
    train = split(args.course, meta, 'train')
    dev = split(args.course, meta, 'development')
    cfg = dict(seed=SEED, code=code(), audit=args.signature, started=now(), passes=PASSES,
               sizes=SIZES, lr=0.002, batch=64, version=str(torch.__version__),
               parameters=sum(p.numel() for p in Reader().parameters()))
    args.output.mkdir()
    settings = args.output/'settings.json'
    write(settings, cfg)
    tok = Tokenizer.from_file(str(args.vocab))
    data = encode(train, tok, guard)
    held = encode(dev, tok, guard)
    trials = [fit(n, cfg, train, data, dev, held, args.output, guard) for n in SIZES]
    output = args.output/'report.json'
    write(output, dict(settings=digest(settings), trials=trials, finished=now()))
    print(digest(output))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'vocab', 'audit', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--signature', required=True)
    run(parser.parse_args())
