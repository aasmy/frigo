"""Resumable single-device bilingual language pretraining from scratch or a verified base."""
import argparse
from collections import Counter
from dataclasses import asdict
from datetime import datetime, timezone
import json
import math
import os
from pathlib import Path
import random
import shutil
import subprocess
import time

import numpy as np
from safetensors.torch import load_file, save_file
import torch
from torch.nn import functional as F
from tokenizers import Tokenizer

from decoder import LanguageModel, Shape
from experiment import digest, read, write

SEED = 47
MICRO = 6
ACCUMULATION = 4
WIDTH = 512
TOKENS = MICRO * ACCUMULATION * WIDTH
PEAK_LR = 0.00045
CONTINUE_LR = 0.00015
REPLAY_LR = 0.000045


def now():
    return datetime.now(timezone.utc).isoformat()


def atomic(path, data):
    pending = path.with_suffix('.pending')
    write(pending, data)
    os.replace(pending, path)


def append(path, data):
    with path.open('a', encoding='utf8') as f:
        print(json.dumps(data, allow_nan=False), file=f, flush=True)


def schedule(progress, peak=PEAK_LR):
    # Warm up to 3% of the run, then decay to 10% of the peak.
    if progress < 0.03:
        return peak * (0.05 + 0.95 * progress / 0.03)
    phase = (min(progress, 1) - 0.03) / 0.97
    return peak * (0.55 + 0.45 * math.cos(math.pi * phase))


class Stream:
    """Visit every full block before repeating one, restoring position by count."""
    def __init__(self, data, seed, columns=WIDTH):
        self.values, self.seed, self.columns = data, seed, columns
        self.blocks = (len(data)-1) // columns
        if self.blocks < 1:
            raise ValueError('Stream too short')
        self.cycle = -1

    def get(self, i):
        cycle, pos = divmod(i, self.blocks)
        if cycle != self.cycle:
            self.order = np.random.default_rng(self.seed + cycle).permutation(self.blocks)
            self.cycle = cycle
        offset = self.order[pos] * self.columns
        return self.values[offset:offset+self.columns+1]


def inputs(folder):
    hashes = json.loads((folder / 'hashes.json').read_text())
    paths = sorted(folder.glob('*.bin'))
    if {p.name for p in paths} != {name for name in hashes if name.endswith('.bin')}:
        raise ValueError('Missing or unexpected token stream')
    for path in [*paths, folder/'tokenizer.json', folder/'counts.json', folder/'input.json']:
        if digest(path) != hashes.get(path.name):
            raise ValueError('Digest mismatch ' + path.name)
    return {p.stem: np.memmap(p, dtype='<u2', mode='r') for p in paths}, hashes


def replay_topic(u, lang):
    if u < (0.006 if lang == 'ar' else 0.018):
        return 'prior-chat'
    if u < 0.06:
        return 'prior-food'
    if u < 0.26:
        return 'prior-general'
    return 'food' if u < 0.33 else 'general'


def add_replay(data, folder, expected):
    prior, hashes = inputs(folder)
    if hashes != expected:
        raise ValueError('Different rehearsal source')
    for lang in ('ar', 'en'):
        for topic in ('general', 'food', 'chat'):
            data[f'train-{lang}-prior-{topic}'] = prior[f'train-{lang}-{topic}']


class Mixer:
    def __init__(self, data):
        self.streams = {k: Stream(v, SEED+1000*i) for i, (k, v) in enumerate(sorted(data.items()))
                        if k.startswith('train-')}
        self.counts = Counter()
        self.replay = 'train-en-prior-chat' in self.streams

    def batch(self, step, sub):
        rng = random.Random((SEED + step * ACCUMULATION + sub) * 1721)
        samples = []
        for i in range(MICRO):
            lang = ('en', 'ar')[i % 2]
            u = rng.random()
            if self.replay:
                topic = replay_topic(u, lang)
            else:
                topic = 'food' if u < 0.06 else 'chat' if u < 0.12 else 'general'
            key = f'train-{lang}-{topic}'
            # Avoid allowing small pools of recurring phrases to dominate.
            if topic != 'general' and (key not in self.streams or
                    self.counts[key] >= self.streams[key].blocks * 5):
                key = f'train-{lang}-general'
            samples.append(self.streams[key].get(self.counts[key]))
            self.counts[key] += 1
        return torch.from_numpy(np.stack(samples).astype(np.int64)).cuda()


def loss_on(model, batch):
    with torch.autocast('cuda', dtype=torch.bfloat16):
        logits = model(batch[:, :-1])
        return F.cross_entropy(logits.flatten(0, 1), batch[:, 1:].reshape(-1))


@torch.inference_mode()
def validation(model, data):
    model.eval()
    losses = {}
    for name, values in data.items():
        if not name.startswith('dev-') or len(values) <= WIDTH:
            continue
        source = Stream(values, SEED)
        n = min(24, source.blocks)
        total = 0
        for start in range(0, n, MICRO):
            rows = [source.get(j) for j in range(start, min(n, start+MICRO))]
            batch = torch.from_numpy(np.stack(rows).astype(np.int64)).cuda()
            total += loss_on(model, batch).item() * len(rows)
        losses[name] = total / n
    model.train()
    return losses


def temperature():
    try:
        text = subprocess.check_output(
            ['nvidia-smi', '--query-gpu=temperature.gpu', '--format=csv,noheader,nounits'],
            timeout=6, text=True, creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))
        return float(text.splitlines()[0])
    except (OSError, ValueError, subprocess.SubprocessError, IndexError):
        return None


def cooling_delay(previous, heat):
    """Adjust idle time per optimizer step without spending the compute budget."""
    if heat is None or not math.isfinite(heat):
        return max(previous, 0.25)
    if heat >= 83:
        return min(1.0, previous + 0.15)
    if heat >= 80:
        return min(1.0, previous + 0.05)
    if heat < 76:
        return max(0.04, previous - 0.015)
    return previous


def save_state(out, state, model, opt):
    # Optimizer moments are needed to resume. Only load locally produced states.
    path = out / 'resume.pending'
    torch.save({'state': state, 'weights': model.state_dict(), 'optimizer': opt.state_dict()}, path)
    os.replace(path, out / 'resume.pt')


def verified_parent(folder, cfg, hashes):
    """Warm start a separate phase with the same vocabulary and evaluation."""
    config = read(folder/'config.json')
    result = read(folder/'result.json')
    if config['shape'] != asdict(cfg) or result['status'] not in ('finished', 'early-stop'):
        raise ValueError('Incomplete or incompatible parent')
    if result['best_step'] <= 0 or digest(folder/'best.safetensors') != result['best_sha256']:
        raise ValueError('Unverified parent weights')
    previous = config['hashes']
    frozen = {f'dev-{lang}-{topic}.bin' for lang in ('en', 'ar')
              for topic in ('general', 'food', 'chat')} | {'tokenizer.json'}
    if any(name not in previous or previous[name] != hashes.get(name) for name in frozen):
        raise ValueError('Changed vocabulary or development streams')
    if any(hashes.get(f'train-{lang}-general.bin') in (None, previous[f'train-{lang}-general.bin'])
           for lang in ('ar', 'en')):
        raise ValueError('Expected new language data')
    return dict(checkpoint=result['best_sha256'], step=result['best_step'],
                config=digest(folder/'config.json'), result=digest(folder/'result.json'))


def thermal_pause(heat):
    return heat is None or not math.isfinite(heat) or heat >= 84


def restore_moments(model, opt, saved, parent):
    if saved['state']['step'] != parent['step'] or saved['state']['best_step'] != parent['step']:
        raise ValueError('Optimizer must correspond to the selected parent')
    weights = model.state_dict()
    if weights.keys() != saved['weights'].keys() or any(
            not torch.equal(t.cpu(), saved['weights'][name]) for name, t in weights.items()):
        raise ValueError('Different optimizer weights')
    opt.load_state_dict(saved['optimizer'])


def train(args):
    out = args.output
    torch.manual_seed(SEED)
    torch.set_num_threads(4)
    data, hashes = inputs(args.tokens)
    tok = Tokenizer.from_file(str(args.tokens/'tokenizer.json'))
    cfg = Shape()
    if tok.get_vocab_size() != cfg.vocab or not torch.cuda.is_bf16_supported():
        raise ValueError('Check device and vocabulary')
    parent = verified_parent(args.parent, cfg, hashes) if args.parent else None
    if parent and read(args.tokens/'input.json').get('previous') != read(args.parent/'config.json')['hashes']:
        raise ValueError('Token expansion is unrelated to parent')
    replay = None
    if args.replay:
        if not parent:
            raise ValueError('Rehearsal requires a parent')
        add_replay(data, args.replay, read(args.parent/'config.json')['hashes'])
        replay = dict(optimizer=digest(args.parent/'resume.pt'), tokens=digest(args.replay/'hashes.json'))
    peak = REPLAY_LR if replay else CONTINUE_LR if parent else PEAK_LR
    mixer = Mixer(data)
    model = LanguageModel(cfg).cuda()
    if parent and not args.resume:
        model.load_state_dict(load_file(str(args.parent/'best.safetensors')))
    parameters = sum(p.numel() for p in model.parameters())
    opt = torch.optim.AdamW([
        {'params': [p for p in model.parameters() if p.ndim >= 2], 'weight_decay': 0.1},
        {'params': [p for p in model.parameters() if p.ndim < 2], 'weight_decay': 0.0}],
        lr=peak, betas=(0.9, 0.95), fused=True)
    if replay and not args.resume:
        saved = torch.load(args.parent/'resume.pt', map_location='cpu', weights_only=True)
        restore_moments(model, opt, saved, parent)
        del saved
    config = dict(shape=asdict(cfg), parameters=parameters, seed=SEED, device=torch.cuda.get_device_name(),
                  micro=MICRO, accumulation=ACCUMULATION, tokens_per_step=TOKENS,
                  peak_lr=peak, parent=parent, replay=replay, duration=args.seconds, torch=str(torch.__version__),
                  cuda=torch.version.cuda, hashes=hashes, precision='bf16 autocast, fp32 parameters')
    if args.resume:
        recorded = json.loads((out/'config.json').read_text())
        recorded.setdefault('parent', None)
        recorded.setdefault('replay', None)
        if (out/'result.json').exists():
            raise ValueError('Run already completed')
        if config != recorded:
            raise ValueError('Cannot change the run inputs on resume')
        saved = torch.load(out/'resume.pt', map_location='cpu', weights_only=True)
        model.load_state_dict(saved['weights'])
        opt.load_state_dict(saved['optimizer'])
        state = saved['state']
        mixer.counts.update(state['blocks'])
        del saved
    else:
        out.mkdir(exist_ok=False, parents=True)
        write(out/'config.json', config)
        for name in ('pretrain.py', 'decoder.py', 'encode_corpus.py', 'corpus.py', 'boundaries.py',
                     'experiment.py'):
            shutil.copyfile(Path(__file__).with_name(name), out/name)
        shutil.copyfile(args.tokens/'tokenizer.json', out/'tokenizer.json')
        state = dict(started=now(), step=0, seconds=0.0, blocks={}, best=1e6, best_step=0, stale=0)
    print('Parameters', parameters, 'tokens per update', TOKENS, 'start step', state['step'])
    last_save = last_log = state['seconds']
    losses = []
    delay = 0.20
    next_probe = 0.0
    heat = None
    while True:
        elapsed = state['seconds']
        finished = elapsed >= args.seconds
        paused = (out/'PAUSE').exists()
        if time.monotonic() >= next_probe:
            heat = temperature()
            delay = max(0.10, cooling_delay(delay, heat))
            next_probe = time.monotonic() + 8
            if thermal_pause(heat):
                state['blocks'] = dict(mixer.counts)
                save_state(out, state, model, opt)
                atomic(out/'status.json', dict(**state, utc=now(), status='temperature-pause',
                                              temperature_c=heat if heat and math.isfinite(heat) else None))
                return
        if state['step'] == 0 or finished or paused or elapsed - last_save >= args.checkpoint:
            scores = validation(model, data)
            key = (scores['dev-ar-general'] + scores['dev-en-general']) / 2
            if not math.isfinite(key):
                raise ArithmeticError('Non-finite validation')
            if key < state['best']:
                save_file(model.state_dict(), str(out/'best.pending'))
                os.replace(out/'best.pending', out/'best.safetensors')
                state.update(best=key, best_step=state['step'], stale=0)
            elif not paused:
                state['stale'] += 1
            last_save = elapsed
            state['blocks'] = dict(mixer.counts)
            overfit = state['stale'] >= 5 and elapsed >= 1800 and key > state['best'] + 0.04
            save_state(out, state, model, opt)
            event = dict(**state, utc=now(), scores=scores, tokens=state['step']*TOKENS,
                         status='paused' if paused else 'early-stop' if overfit else
                         'finished' if finished else 'running')
            append(out/'validation.jsonl', event)
            atomic(out/'status.json', event)
            print('Validated', state['step'], elapsed, scores, flush=True)
            if paused or finished or overfit:
                if not paused:
                    write(out/'result.json', dict(**event, best_sha256=digest(out/'best.safetensors'),
                                                  peak_bytes=torch.cuda.max_memory_allocated()))
                return
        lr = schedule(elapsed / args.seconds, peak)
        for group in opt.param_groups:
            group['lr'] = lr
        start = time.monotonic()
        opt.zero_grad(set_to_none=True)
        current = torch.zeros((), device='cuda')
        for sub in range(ACCUMULATION):
            loss = loss_on(model, mixer.batch(state['step'], sub)) / ACCUMULATION
            current += loss.detach()
            loss.backward()
        norm = torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0, error_if_nonfinite=True)
        opt.step()
        value = current.item()
        torch.cuda.synchronize()
        # A suspended laptop or stalled driver must not consume the training budget.
        duration = time.monotonic() - start
        state['seconds'] += min(duration, 10.0)
        state['step'] += 1
        if not math.isfinite(value):
            raise ArithmeticError('Non-finite training')
        losses.append(value)
        if state['seconds'] - last_log >= 30 or state['step'] == 1:
            event = dict(step=state['step'], utc=now(), seconds=state['seconds'], lr=lr,
                         tokens=state['step']*TOKENS, mean_loss=sum(losses)/len(losses),
                         tokens_per_second=round(len(losses)*TOKENS/(state['seconds']-last_log)),
                         gradient_norm=norm.item(), temperature_c=heat, idle_per_step=delay, status='running',
                         peak_bytes=torch.cuda.max_memory_allocated())
            append(out/'progress.jsonl', event)
            atomic(out/'status.json', event)
            print(event, flush=True)
            losses.clear()
            last_log = state['seconds']
        time.sleep(delay)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('tokens', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--seconds', type=int, default=8100)
    parser.add_argument('--checkpoint', type=int, default=300)
    parser.add_argument('--parent', type=Path)
    parser.add_argument('--replay', type=Path)
    parser.add_argument('--resume', action='store_true')
    options = parser.parse_args()
    if options.seconds <= 0 or options.checkpoint <= 0:
        parser.error('Durations must be positive')
    train(options)
