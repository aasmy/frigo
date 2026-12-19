"""Local, read-only after creation, float32 activations for a fixed frozen prefix."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import time

import numpy as np
import torch
from tokenizers import Tokenizer
from safetensors.torch import load_file

from decoder import LanguageModel, Shape
from experiment import digest, read, write
from focused_fit import Guard, BUDGET, target_loss, trainable
from frozen_layers import gradients, prefix, tail_loss
from posttrain import batches, encode_turn, load_course, verify_base


def frozen_signature(model):
    sha = hashlib.sha256()
    for name, layer in [('tokens', model.tokens), ('pos', model.pos), ('early', model.layers[:-2])]:
        for key, value in layer.named_parameters():
            if value.requires_grad or value.dtype != torch.float32 or value.device.type != 'cpu':
                raise ValueError('Expected fixed float32 CPU parameters')
            sha.update((name+'.'+key+str(tuple(value.shape))).encode())
            sha.update(value.detach().contiguous().numpy())
    return sha.hexdigest()


def layout(model, rows):
    if not rows:
        raise ValueError('Empty input')
    offsets = [0]
    sha = hashlib.sha256()
    for x, y in rows:
        if not 2 <= len(x) <= model.cfg.context or len(x) != len(y):
            raise ValueError('Invalid lengths')
        offsets.append(offsets[-1]+len(x)-1)
        sha.update(json.dumps([x, y], separators=(',', ':')).encode())
    return dict(offsets=offsets, rows=sha.hexdigest(), width=model.cfg.width,
                heads=model.cfg.heads, frozen=frozen_signature(model),
                code={n: digest(Path(__file__).with_name(n)) for n in
                      ('prefix_store.py', 'decoder.py', 'frozen_layers.py')})


def create(folder, model, rows, guard):
    meta = layout(model, rows)
    size = meta['offsets'][-1]*meta['width']*4
    folder.mkdir(parents=True, exist_ok=False)
    if shutil.disk_usage(folder).free < size + 1024**3:
        raise InterruptedError('Insufficient space for states')
    path = folder/'states.f32'
    with path.open('xb') as stream:
        for group in batches(rows, BUDGET):
            guard.wait()
            for state in prefix(model, group):
                if not torch.isfinite(state).all():
                    raise ArithmeticError('Nonfinite state')
                stream.write(state.contiguous().numpy().astype('<f4', copy=False))
    if path.stat().st_size != size:
        raise ValueError('Incomplete states')
    write(folder/'index.json', dict(meta, states=digest(path)))
    return digest(folder/'index.json')


class Store:
    def __init__(self, folder, signature, model, rows):
        index = folder/'index.json'
        if digest(index) != signature:
            raise ValueError('Changed index')
        meta = read(index)
        path = folder/'states.f32'
        if meta.pop('states') != digest(path) or meta != layout(model, rows):
            raise ValueError('Wrong cache, weights or examples')
        self.offsets = meta['offsets']
        self.data = np.memmap(path, mode='r', dtype='<f4', shape=(self.offsets[-1], meta['width']))

    def get(self, index):
        if not 0 <= index < len(self.offsets)-1:
            raise IndexError(index)
        a, b = self.offsets[index:index+2]
        return torch.from_numpy(self.data[a:b].copy())


def benchmark(args):
    torch.set_num_threads(2)
    guard = Guard(args.folder)
    guard.wait()
    data, meta = load_course(args.course)
    base = verify_base(args, meta)
    if digest(args.own/'decoder.py') != digest(Path(__file__).with_name('decoder.py')):
        raise ValueError('Different decoder')
    model = LanguageModel(Shape())
    model.load_state_dict(load_file(str(args.own/'best.safetensors')))
    params = trainable(model)
    tok = Tokenizer.from_file(str(args.own/'tokenizer.json'))
    sample = data['train'][::max(1, len(data['train'])//24)][:24]
    rows = [encode_turn(tok, row, True) for row in sample]
    start = time.perf_counter()
    signature = create(args.folder, model, rows, guard)
    created = time.perf_counter()-start
    start = time.perf_counter()
    states = Store(args.folder, signature, model, rows)
    opened = time.perf_counter()-start
    order = list(range(0, len(rows), 2))+list(range(1, len(rows), 2))
    timings = []
    for k in range(0, len(order), 4):
        guard.wait()
        selected = order[k:k+4]
        batch = [rows[i] for i in selected]
        start = time.perf_counter()
        saved = [states.get(i) for i in selected]
        loaded = time.perf_counter()-start
        start = time.perf_counter()
        a, grads = gradients(tail_loss(model, saved, [y for _, y in batch]), params)
        reused = time.perf_counter()-start
        start = time.perf_counter()
        b, expected = gradients(target_loss(model, batch), params)
        ordinary = time.perf_counter()-start
        torch.testing.assert_close(a, b, rtol=1e-5, atol=1e-6)
        error = 0.
        for x, y in zip(grads, expected, strict=True):
            torch.testing.assert_close(x, y, rtol=1e-4, atol=1e-6)
            error = max(error, float((x-y).abs().max()))
        timings.append(dict(indices=selected, max_error=error, delta=a-b, loaded=loaded,
                            reused=reused, ordinary=ordinary))
    totals = {key: sum(t[key] for t in timings) for key in ('loaded', 'reused', 'ordinary')}
    write(args.folder/'benchmark.json', dict(index=signature, base=base, course=digest(args.course/'manifest.json'),
          created=created, opened=opened, timings=timings, totals=totals))
    print(created, opened, totals, max(t['max_error'] for t in timings))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'own', 'folder'):
        parser.add_argument(name, type=Path)
    benchmark(parser.parse_args())
