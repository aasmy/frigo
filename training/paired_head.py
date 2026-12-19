"""Controlled next-token experiment on frozen states from training kitchens."""
import argparse
from collections import Counter
from pathlib import Path
import random

import torch
from torch import nn
from torch.nn import functional as F
from safetensors.torch import load_file, save_file

from decoder import LanguageModel, Shape
from experiment import digest, read, write
from focused_fit import Guard
from paired_loss import pairs, contrast
from posttrain import verify_base
from pretrain import now


def split(rows, held):
    learn = [i for i, r in enumerate(rows) if r['record'] not in held]
    dev = [i for i, r in enumerate(rows) if r['record'] in held]
    if not learn or not dev or {rows[i]['record'] for i in dev} != set(held):
        raise ValueError('Missing kitchens')
    if {rows[i]['group'] for i in learn} != {rows[i]['group'] for i in dev}:
        raise ValueError('Unmatched groups')
    return learn, dev


@torch.no_grad()
def features(model, inputs):
    if model.training or not inputs or not all(inputs):
        raise ValueError('Expected nonempty prefixes in evaluation mode')
    lengths = torch.tensor([len(ids) for ids in inputs])
    ids = nn.utils.rnn.pad_sequence([torch.tensor(row) for row in inputs], batch_first=True)
    x = model.tokens(ids)+model.pos(torch.arange(ids.shape[1]))
    for layer in model.layers:
        x = layer(x)
    result = model.norm(x[torch.arange(len(inputs)), lengths-1])
    if not torch.isfinite(result).all():
        raise ValueError('Nonfinite states')
    return result


class Readout(nn.Module):
    def __init__(self, width, rank=64):
        super().__init__()
        self.down = nn.Linear(width, rank)
        self.up = nn.Linear(rank, width, bias=False)
        nn.init.zeros_(self.up.weight)

    def forward(self, x, projection):
        return F.linear(x+self.up(F.gelu(self.down(x))), projection)


def objective(logits, tokens, scale):
    full = F.cross_entropy(logits.flatten(0, 1), tokens.flatten())
    return full + scale*contrast(logits, tokens)


@torch.no_grad()
def assess(head, projection, x, y, rows, dev):
    totals = {}
    for key in ['all']+sorted({rows[i]['group'] for i in dev}):
        idx = [i for i in dev if key == 'all' or rows[i]['group'] == key]
        logits = head(x[idx], projection)
        labels = y[idx]
        correct = logits.argmax(-1) == labels
        real = logits.gather(-1, labels.unsqueeze(-1))
        other = logits.gather(-1, labels.flip(1).unsqueeze(-1))
        preferred = (real > other).squeeze(-1)
        totals[key] = dict(pairs=len(idx), tokens=int(correct.sum()), both=int(correct.all(1).sum()),
                           preferred=int(preferred.sum()), paired=int(preferred.all(1).sum()),
                           nll=float(F.cross_entropy(logits.flatten(0, 1), labels.flatten())))
    return totals


def fit(projection, x, y, rows, train, dev, scale, guard, seed, passes):
    torch.manual_seed(seed)
    head = Readout(x.shape[-1])
    opt = torch.optim.AdamW(head.parameters(), lr=0.002, weight_decay=0.01)
    rng = random.Random(seed)
    order = list(train)
    history = []
    for epoch in range(passes):
        rng.shuffle(order)
        for start in range(0, len(order), 32):
            guard.wait()
            idx = order[start:start+32]
            opt.zero_grad(set_to_none=True)
            loss = objective(head(x[idx], projection), y[idx], scale)
            if not torch.isfinite(loss):
                raise ValueError('Nonfinite loss')
            loss.backward()
            torch.nn.utils.clip_grad_norm_(head.parameters(), 1., error_if_nonfinite=True)
            opt.step()
        guard.wait()
        history.append(assess(head, projection, x, y, rows, dev))
    return head, history


def run(args):
    torch.set_num_threads(2)
    folder = args.output
    guard = Guard(folder)
    guard.wait()
    base = verify_base(args, read(args.course/'manifest.json'))
    if digest(args.own/'decoder.py') != digest(Path(__file__).with_name('decoder.py')):
        raise ValueError('Changed decoder')
    rows = list(pairs(args.course, args.own/'tokenizer.json'))
    if Counter(r['record'] for r in rows) != {k: 24 for k in range(40)}:
        raise ValueError('Different kitchen inventory')
    held = sorted(random.Random(47).sample(range(40), 8))
    train, dev = split(rows, held)
    cfg = dict(base=base, manifest=digest(args.course/'manifest.json'), held=held, train=len(train),
               dev=len(dev), seed=47, passes=6, scales=[0., 1.], started=now(),
               code={n: digest(Path(__file__).with_name(n)) for n in
                     ('paired_head.py', 'paired_loss.py', 'decoder.py', 'posttrain.py')})
    folder.mkdir(parents=True, exist_ok=False)
    write(folder/'settings.json', cfg)
    model = LanguageModel(Shape()).eval().requires_grad_(False)
    model.load_state_dict(load_file(str(args.own/'best.safetensors')))
    batches = []
    for start in range(0, len(rows), 3):
        guard.wait()
        p = [ids for r in rows[start:start+3] for ids in r['inputs']]
        batches.append(features(model, p))
        if (start+3) % 120 == 0:
            print('Pairs encoded', start+3, flush=True)
    x = torch.cat(batches).view(len(rows), 2, -1)
    y = torch.tensor([r['tokens'] for r in rows])
    projection = model.tokens.weight.detach()
    del model
    report = dict(settings=digest(folder/'settings.json'), trials=[])
    for scale in cfg['scales']:
        head, history = fit(projection, x, y, rows, train, dev, scale, guard, cfg['seed'], cfg['passes'])
        output = folder/('ordinary.safetensors' if scale == 0 else 'paired.safetensors')
        save_file(head.state_dict(), str(output))
        report['trials'].append(dict(scale=scale, history=history, head=digest(output)))
        print(scale, history[-1]['all'])
    report['end'] = now()
    write(folder/'report.json', report)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'own', 'output'):
        parser.add_argument(name, type=Path)
    run(parser.parse_args())
