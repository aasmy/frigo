"""Limited CPU instruction fit from a completed independent language checkpoint."""
import argparse
import ctypes
import math
import os
from pathlib import Path
import random
import shutil
import time

import torch
from torch.nn import functional as F
from safetensors.torch import load_file, save_file
from tokenizers import Tokenizer

from decoder import LanguageModel, Shape
from experiment import digest, read, write
from instruction_check import audit
from posttrain import batches, encode_turn, load_course, supervised, verify_base
from pretrain import SEED, append, atomic, now, temperature

SOURCES = ('focused_fit.py', 'decoder.py', 'posttrain.py', 'pretrain.py', 'experiment.py',
           'instruction_check.py', 'response_checks.py', 'boundaries.py', 'focused_course.py',
           'repetition.py')
BUDGET = 1024
PASSES = 3


def trainable(model):
    if len(model.layers) < 2 or model.tokens.weight.device.type != 'cpu':
        raise ValueError('Expected an independent CPU decoder')
    model.requires_grad_(False)
    for module in (*model.layers[-2:], model.norm):
        module.requires_grad_(True)
    return [p for p in model.parameters() if p.requires_grad]


def target_loss(model, batch):
    width = max(len(ids) for ids, _ in batch)
    def stack(i, fill):
        return torch.tensor([row[i]+[fill]*(width-len(row[i])) for row in batch])
    ids, targets = stack(0, 0)[:, :-1], stack(1, -100)[:, 1:]
    x = model.tokens(ids) + model.pos(torch.arange(width-1))
    for layer in model.layers:
        x = layer(x)
    # The output projection is token-local. Project only supervised positions.
    mask = targets.ne(-100)
    logits = F.linear(model.norm(x[mask]), model.tokens.weight)
    return F.cross_entropy(logits, targets[mask])


def step(model, params, opt, group):
    count = sum(supervised(batch) for batch in group)
    opt.zero_grad(set_to_none=True)
    value = 0.
    for batch in group:
        loss = target_loss(model, batch)*(supervised(batch)/count)
        if not torch.isfinite(loss):
            raise ArithmeticError('Nonfinite loss')
        loss.backward()
        value += loss.item()
    norm = torch.nn.utils.clip_grad_norm_(params, 1., error_if_nonfinite=True)
    opt.step()
    return value, count, norm.item()


def check_power():
    if os.name == 'nt':
        status = (ctypes.c_ubyte*12)()
        if ctypes.windll.kernel32.GetSystemPowerStatus(status) and status[0] == 0:
            raise InterruptedError('Power disconnected')
        memory = (ctypes.c_ulonglong*8)()
        memory[0] = ctypes.sizeof(memory)
        if ctypes.windll.kernel32.GlobalMemoryStatusEx(memory) and memory[2] < 1024**3:
            raise InterruptedError('Low available memory')


class Guard:
    def __init__(self, out):
        self.out, self.next_check, self.heat = out, 0, None

    def wait(self):
        if (self.out/'PAUSE').exists():
            raise InterruptedError('Manual pause')
        if time.monotonic() >= self.next_check:
            check_power()
            self.heat = temperature()
            if self.heat is None or not math.isfinite(self.heat) or self.heat >= 80:
                raise InterruptedError('Missing GPU temperature or cooling needed')
            self.next_check = time.monotonic()+8
        time.sleep(0.2 if self.heat >= 74 else 0.025)


@torch.inference_mode()
def validation(model, data, guard):
    model.eval()
    total = 0.
    for batch in batches(data, BUDGET):
        guard.wait()
        total += target_loss(model, batch).item()*supervised(batch)
    value = total/supervised(data)
    if not math.isfinite(value):
        raise ArithmeticError('Nonfinite validation loss')
    return value


def checkpoint(out, model, opt, state):
    subset = {k: v.detach() for k, v in model.named_parameters() if v.requires_grad}
    pending = out/'tail.pending'
    torch.save(dict(tail=subset, optimizer=opt.state_dict(), state=state), pending)
    os.replace(pending, out/'tail.pt')
    atomic(out/'status.json', state)


def restore(out, model, opt, signature):
    saved = torch.load(out/'tail.pt', map_location='cpu', weights_only=True)
    expected = {k for k, p in model.named_parameters() if p.requires_grad}
    if saved['tail'].keys() != expected or saved['state']['signature'] != signature:
        raise ValueError('Wrong training state')
    model.load_state_dict(saved['tail'], strict=False)
    opt.load_state_dict(saved['optimizer'])
    return saved['state']


def fit(args):
    torch.set_num_threads(2)
    torch.manual_seed(SEED)
    check_power()
    out = args.output
    screen = audit(args.course)
    if not screen['eligible'] or screen['routing_misses']:
        raise ValueError('Course has unresolved review findings')
    rows, meta = load_course(args.course)
    base = verify_base(args, meta)
    if digest(args.own/'decoder.py') != digest(Path(__file__).with_name('decoder.py')):
        raise ValueError('Changed independent decoder')
    if digest(Path(__file__).with_name('posttrain.py')) != meta['files']['posttrain.py']:
        raise ValueError('Different encoding code')
    tok = Tokenizer.from_file(str(args.own/'tokenizer.json'))
    train, dev = [[encode_turn(tok, r, True) for r in rows[split]] for split in ('train', 'validation')]
    model = LanguageModel(Shape())
    model.load_state_dict(load_file(str(args.own/'best.safetensors')))
    params = trainable(model)
    settings = dict(track='own', course=screen['manifest'], base=base, budget=BUDGET,
                    epochs=PASSES, accumulation=2, seed=SEED, lr=0.0001, threads=2,
                    parameters=sum(p.numel() for p in params), train=len(train), validation=len(dev),
                    version=str(torch.__version__), code={n: digest(Path(__file__).with_name(n))
                                                        for n in SOURCES})
    opt = torch.optim.AdamW(params, lr=settings['lr'], weight_decay=0.01, foreach=False)
    if args.resume:
        if ((out/'metrics.json').exists() or settings != read(out/'settings.json')
                or (out/'PAUSE').exists() or screen != read(out/'screen.json')):
            raise ValueError('Finished, paused or different experiment')
        state = restore(out, model, opt, digest(out/'settings.json'))
    else:
        out.mkdir(exist_ok=False, parents=True)
        for name in SOURCES:
            shutil.copyfile(Path(__file__).with_name(name), out/name)
        write(out/'settings.json', settings)
        write(out/'screen.json', screen)
        state = dict(signature=digest(out/'settings.json'), start=now(), epoch=1, group=0, updates=0,
                     targets=0, best=None, selected=0, epochs=[], initial=None)
        checkpoint(out, model, opt, state)
    guard = Guard(out)
    try:
        if state['initial'] is None:
            state['initial'] = validation(model, dev, guard)
            state['best'] = state['initial']
            checkpoint(out, model, opt, state)
            print('Initial validation', state['initial'], flush=True)
        while state['epoch'] <= PASSES:
            model.train()
            shuffled = train.copy()
            random.Random(SEED+state['epoch']).shuffle(shuffled)
            parts = list(batches(shuffled, BUDGET))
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
                if state['updates'] % 20 == 1:
                    print(event, flush=True)
            value = validation(model, dev, guard)
            state['epochs'].append(dict(epoch=state['epoch'], validation=value, time=now()))
            if value >= state['best']:
                break
            save_file(model.state_dict(), str(out/'candidate.pending'))
            os.replace(out/'candidate.pending', out/'candidate.safetensors')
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


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'own', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--resume', action='store_true')
    fit(parser.parse_args())
