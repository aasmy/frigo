"""Fit full conversational replies with the earlier CPU decoder protocol."""
import argparse
from pathlib import Path
import random
import shutil

import torch
from safetensors.torch import load_file, save_file
from tokenizers import Tokenizer

from decoder import LanguageModel, Shape
from experiment import digest, read, write
from focused_fit import (BUDGET, PASSES, SOURCES, Guard, checkpoint, check_power, restore,
                         step, trainable, validation)
from instruction_check import audit
from market_course import ROOT
from market_fit import split
from posttrain import batches, encode_turn, load_course, verify_base
from pretrain import SEED, append, atomic, now
from reply_check import CHECKS
from reply_course import FILES

BASE = '6e9cadd61402eb9633e2cfaf9730d9beca0a86998dce28aef4351a359cb7a7c3'
CHECKED = 'b9a4c72c1219cd8ffdb10b4c96ddc585ccc88d70244c12c52538a4e858181509'
CODE = sorted(set(SOURCES+CHECKS+FILES+('reply_fit.py',)))


def reviewed(sentences, review, vocabulary):
    if digest(review) != CHECKED:
        raise ValueError('Different sentence review')
    report = read(review)
    if (digest(sentences/'manifest.json') != report['source'] or report['vocabulary'] != vocabulary
            or report['code'] != {f: digest(ROOT/f) for f in CHECKS}):
        raise ValueError('Changed review materials')
    meta = read(sentences/'manifest.json')
    if meta['files'] != {f: digest(ROOT/f) for f in FILES} or meta['audit'] != report['audit']:
        raise ValueError('Unverified sentence sources')
    return report, meta


def supplement(sentences, review, vocabulary):
    report, meta = reviewed(sentences, review, vocabulary)
    # A complete record includes both languages, both sides and all follow-ups.
    # Prefix selection is fixed before looking at any development results.
    rows = split(sentences, meta, 'train')
    if len(rows) != report['splits']['train']['rows']:
        raise ValueError('Unexpected batch size')
    extra = rows[:1920]
    if len(extra) != 1920 or any(row['record'] != i//20 for i, row in enumerate(extra)):
        raise ValueError('Incomplete kitchen blocks')
    return extra


def optimize(model, params, opt, train, dev, guard, out, state):
    try:
        if state['initial'] is None:
            state['best'] = state['initial'] = validation(model, dev, guard)
            checkpoint(out, model, opt, state)
            print('Initial validation', state['initial'], flush=True)
        while state['epoch'] <= PASSES:
            model.train()
            order = train.copy()
            random.Random(SEED+state['epoch']).shuffle(order)
            parts = list(batches(order, BUDGET))
            for i in range(state['group'], len(parts), 2):
                guard.wait()
                loss, count, norm = step(model, params, opt, parts[i:i+2])
                state.update(group=i+2, updates=state['updates']+1, targets=state['targets']+count)
                event = dict(utc=now(), epoch=state['epoch'], update=state['updates'], batch=i,
                             batches=len(parts), loss=loss, gradient_norm=norm, targets=count,
                             gpu_temperature=guard.heat)
                append(out/'updates.jsonl', event)
                if state['updates'] % 40 == 0:
                    checkpoint(out, model, opt, state)
                if state['updates'] % 40 == 1:
                    print(event, flush=True)
            value = validation(model, dev, guard)
            state['epochs'].append(dict(epoch=state['epoch'], validation=value, time=now()))
            if value >= state['best']:
                break
            save_file(model.state_dict(), str(out/'candidate.pending'))
            (out/'candidate.pending').replace(out/'candidate.safetensors')
            state.update(selected=state['epoch'], best=value, epoch=state['epoch']+1, group=0)
            checkpoint(out, model, opt, state)
    except InterruptedError as error:
        checkpoint(out, model, opt, state)
        print('Paused', str(error), flush=True)
        return
    atomic(out/'status.json', state)
    write(out/'metrics.json', dict(finished=True, improved=state['selected'] > 0, end=now(), fit=state))
    write(out/'hashes.json', {p.name: digest(p) for p in out.iterdir() if p.is_file()})
    print(state, flush=True)


def run(args):
    torch.set_num_threads(2)
    torch.manual_seed(SEED)
    check_power()
    out = args.output
    if out.exists() != args.resume or (out/'metrics.json').exists() or (out/'PAUSE').exists():
        raise ValueError('Wrong output state')
    screen = audit(args.course)
    if screen['manifest'] != BASE or not screen['eligible'] or screen['routing_misses']:
        raise ValueError('Unverified core course')
    rows, meta = load_course(args.course)
    base = verify_base(args, meta)
    if (digest(args.own/'decoder.py') != digest(ROOT/'decoder.py')
            or digest(ROOT/'posttrain.py') != meta['files']['posttrain.py']):
        raise ValueError('Changed training code')
    extra = supplement(args.sentences, args.review, meta['vocabulary'])
    tok = Tokenizer.from_file(str(args.own/'tokenizer.json'))
    train = [encode_turn(tok, r, True) for r in rows['train']+extra]
    dev = [encode_turn(tok, r, True) for r in rows['validation']]
    with torch.device('meta'):
        model = LanguageModel(Shape())
    weights = load_file(str(args.own/'best.safetensors'))
    model.load_state_dict({k: v.clone() for k, v in weights.items()}, assign=True)
    del weights
    params = trainable(model)
    settings = dict(track='own', course=BASE, supplement=CHECKED, records=list(range(96)),
                    base=base, budget=BUDGET, epochs=PASSES, accumulation=2, seed=SEED,
                    lr=0.0001, threads=2, parameters=sum(p.numel() for p in params),
                    train=len(train), validation=len(dev), version=str(torch.__version__),
                    code={n: digest(ROOT/n) for n in CODE})
    opt = torch.optim.AdamW(params, lr=settings['lr'], weight_decay=0.01, foreach=False)
    if args.resume:
        if settings != read(out/'settings.json') or screen != read(out/'screen.json'):
            raise ValueError('Changed settings')
        state = restore(out, model, opt, digest(out/'settings.json'))
    else:
        out.mkdir(parents=True)
        for name in CODE:
            shutil.copyfile(ROOT/name, out/name)
        write(out/'settings.json', settings)
        write(out/'screen.json', screen)
        state = dict(signature=digest(out/'settings.json'), start=now(), epoch=1, group=0, updates=0,
                     targets=0, best=None, selected=0, epochs=[], initial=None)
        checkpoint(out, model, opt, state)
    optimize(model, params, opt, train, dev, Guard(out), out, state)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'own', 'sentences', 'review', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--resume', action='store_true')
    run(parser.parse_args())
