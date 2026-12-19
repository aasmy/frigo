"""Measure reuse of frozen decoder outputs before changing the training path."""
import argparse
import math
from pathlib import Path
import time

import torch
from torch.nn import functional as F
from safetensors.torch import load_file
from tokenizers import Tokenizer

from decoder import LanguageModel, Shape
from experiment import digest, write
from focused_fit import BUDGET, Guard, target_loss, trainable
from posttrain import batches, encode_turn, load_course, verify_base


def prefix(model, batch):
    if (any(p.requires_grad for p in model.tokens.parameters()) or
            any(p.requires_grad for p in model.pos.parameters()) or
            any(p.requires_grad for layer in model.layers[:-2] for p in layer.parameters())):
        raise ValueError('The prefix must be frozen')
    if not batch or any(len(x) != len(y) or len(x) < 2 for x, y in batch):
        raise ValueError('Invalid input lengths')
    width = max(len(ids) for ids, _ in batch)-1
    ids = torch.tensor([x[:-1]+[0]*(width-len(x)+1) for x, _ in batch])
    x = model.tokens(ids) + model.pos(torch.arange(width))
    for layer in model.layers[:-2]:
        x = layer(x)
    # Future positions do not affect earlier states in a causal layer.
    return [state[:len(ids)-1].clone() for state, (ids, _) in zip(x, batch, strict=True)]


def tail_loss(model, states, labels):
    if not states or any(x.requires_grad or x.shape != (len(y)-1, model.cfg.width)
                         for x, y in zip(states, labels, strict=True)):
        raise ValueError('Incompatible saved states')
    x = torch.nn.utils.rnn.pad_sequence(states, batch_first=True)
    width = x.shape[1]
    targets = torch.tensor([y[1:]+[-100]*(width-len(y)+1) for y in labels])
    mask = targets.ne(-100)
    if not mask.any():
        raise ValueError('No supervised positions')
    for layer in model.layers[-2:]:
        x = layer(x)
    logits = F.linear(model.norm(x[mask]), model.tokens.weight)
    return F.cross_entropy(logits, targets[mask])


def gradients(loss, params):
    if not torch.isfinite(loss):
        raise ValueError('Nonfinite benchmark loss')
    return loss.item(), torch.autograd.grad(loss, params)


def compare(model, params, batch, alternate=False):
    labels = [y for _, y in batch]
    start = time.perf_counter()
    states = prefix(model, batch)
    init = time.perf_counter()-start
    methods = {'ordinary': lambda: target_loss(model, batch),
               'reuse': lambda: tail_loss(model, states, labels)}
    times, results = {}, {}
    for key in (list(reversed(methods)) if alternate else list(methods)):
        start = time.perf_counter()
        results[key] = gradients(methods[key](), params)
        times[key] = time.perf_counter()-start
    left, right = results['ordinary'], results['reuse']
    if not math.isclose(left[0], right[0], abs_tol=1e-6):
        raise ValueError('Different loss')
    error = 0.
    for a, b in zip(left[1], right[1], strict=True):
        torch.testing.assert_close(a, b, rtol=1e-4, atol=1e-6)
        error = max(error, float((a-b).abs().max()))
    return dict(loss=left[0], reused_loss=right[0], max_abs_gradient_error=error,
                prefix=init, **times, rows=len(batch))


def benchmark(args):
    torch.set_num_threads(2)
    if args.output.exists():
        raise ValueError('Use a fresh report')
    guard = Guard(args.output.parent)
    guard.wait()
    data, meta = load_course(args.course)
    base = verify_base(args, meta)
    if digest(args.own/'decoder.py') != digest(Path(__file__).with_name('decoder.py')):
        raise ValueError('Different decoder')
    tok = Tokenizer.from_file(str(args.own/'tokenizer.json'))
    model = LanguageModel(Shape())
    model.load_state_dict(load_file(str(args.own/'best.safetensors')))
    params = trainable(model)
    encoded = [encode_turn(tok, row, True) for row in data['train']]
    parts = list(batches(encoded, BUDGET))
    checks = []
    for i in range(6):
        guard.wait()
        index = i*(len(parts)-1)//5
        checks.append(dict(index=index, **compare(model, params, parts[index], i % 2)))
    total = {k: sum(r[k] for r in checks) for k in ('ordinary', 'prefix', 'reuse', 'rows')}
    size = sum(len(ids)-1 for ids, _ in encoded)*model.cfg.width*model.tokens.weight.element_size()
    write(args.output, dict(course=digest(args.course/'manifest.json'), base=base,
          checks=checks, totals=total, estimated_bytes=size, sources={name:
          digest(Path(__file__).with_name(name)) for name in
          ('frozen_layers.py', 'focused_fit.py', 'decoder.py', 'posttrain.py')}))
    print(total, size, max(r['max_abs_gradient_error'] for r in checks))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'own', 'output'):
        parser.add_argument(name, type=Path)
    benchmark(parser.parse_args())
