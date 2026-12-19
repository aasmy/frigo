"""Incremental greedy decoding for the private CPU evaluator."""
import argparse
from pathlib import Path
import time

import torch
from torch.nn import functional as F

from experiment import digest, read, write
from posttrain import LIMIT, load_course, own_prompt, own_reply
from preference_probe import candidate


class Prefix:
    """Per-answer attention state. Never share this across conversations."""

    def __init__(self, model):
        if model.training or model.tokens.weight.device.type != 'cpu':
            raise ValueError('Expected an evaluation model on CPU')
        self.model = model
        self.length = 0
        self.keys, self.values = [], []

    @torch.inference_mode()
    def advance(self, ids):
        model = self.model
        n = len(ids)
        end = self.length + n
        if n == 0 or end > model.cfg.context or (self.length and n != 1):
            raise ValueError('Invalid prefix extension')
        x = model.tokens(torch.tensor([ids])) + model.pos(torch.arange(self.length, end))
        width = model.cfg.width
        for i, layer in enumerate(model.layers):
            values = layer.qkv(layer.norm1(x)).view(1, n, 3, layer.heads, width // layer.heads)
            q, k, v = values.permute(2, 0, 3, 1, 4).unbind()
            if not self.length:
                shape = (1, layer.heads, model.cfg.context, width // layer.heads)
                self.keys.append(k.new_empty(shape))
                self.values.append(v.new_empty(shape))
            self.keys[i][:, :, self.length:end].copy_(k)
            self.values[i][:, :, self.length:end].copy_(v)
            # Only the first block needs causal masking. A single new query
            # attends to every cached position including its own.
            attention = F.scaled_dot_product_attention(q, self.keys[i][:, :, :end],
                self.values[i][:, :, :end], is_causal=self.length == 0)
            x = x + layer.out(attention.transpose(1, 2).reshape(1, n, width))
            a, b = layer.up(layer.norm2(x)).chunk(2, dim=-1)
            x = x + layer.down(F.silu(a) * b)
        self.length = end
        return F.linear(model.norm(x[:, -1:]), model.tokens.weight)


def reply(model, tok, messages):
    part = own_prompt(tok, messages)
    budget = min(LIMIT, model.cfg.context-len(part))
    if budget <= 0:
        return '', False, 0
    prefix = Prefix(model)
    result = []
    for _ in range(budget):
        index = prefix.advance(part)[0, 0].argmax().item()
        if index < 5:
            return tok.decode(result).strip(), index == 1, budget
        result.append(index)
        part = [index]
    return tok.decode(result).strip(), False, budget


def benchmark(course, run, vocab, old, out):
    if out.exists():
        raise ValueError('Use a new report path')
    data, meta = load_course(course)
    previous = read(old/'review.json')
    if (previous['course'] != digest(course/'manifest.json') or previous['run'] != digest(run/'hashes.json')
            or previous['replies'] != digest(old/'replies.json') or meta['vocabulary'] != digest(vocab)):
        raise ValueError('Different baseline')
    rows = [r for r in data['test'] if r['topic'] == 'recall']
    expected = read(old/'replies.json')
    model, tok = candidate(run, vocab)
    samples = []
    for index, (row, target) in enumerate(zip(rows, expected, strict=True)):
        messages = row['messages']
        start = time.perf_counter()
        answer = reply(model, tok, messages)
        elapsed = time.perf_counter()-start
        if answer != (target['reply'], target['ended'], target['budget']):
            raise ValueError('Output changed on case '+str(index))
        samples.append(dict(index=index, lang=row['lang'], seconds=elapsed))
    times = {'full': [], 'incremental': []}
    # Alternate order across the first two English and two Arabic examples.
    for i in range(4):
        for name in (list(times) if i % 2 == 0 else list(reversed(times))):
            messages = rows[i]['messages']
            start = time.perf_counter()
            output = (own_reply(model, tok, messages, device='cpu') if name == 'full'
                      else reply(model, tok, messages))
            times[name].append(time.perf_counter()-start)
            if output != tuple(expected[i][k] for k in ('reply', 'ended', 'budget')):
                raise ValueError('Benchmark output mismatch')
    write(out, dict(evidence=digest(old/'review.json'), code=digest(Path(__file__)),
                    threads=torch.get_num_threads(), checks=samples, times=times))
    print('Verified', len(samples), 'answers', {k: sum(v) for k, v in times.items()})


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'run', 'vocab', 'old', 'out'):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    benchmark(args.course, args.run, args.vocab, args.old, args.out)
