"""A fully local, random-initialized causal decoder for a controlled small-data comparison."""
import argparse
import math
from pathlib import Path
import random
import time

import torch
from torch import nn
from torch.nn import functional as F
from safetensors.torch import load_file, save_file
from tokenizers import Tokenizer, decoders, models, pre_tokenizers, trainers

from course import build_course
from experiment import finish_run, start_run, write
from survey import SHA

SPECIAL = ['<pad>', '<end>', '<system>', '<user>', '<assistant>']
PAD, END = 0, 1
SEED = 47
CONTEXT = 640
WIDTH = 256
LAYERS = 4
HEADS = 4
VOCAB = 2048


def tokenizer_for(train):
    tok = Tokenizer(models.BPE())
    tok.pre_tokenizer = pre_tokenizers.ByteLevel(add_prefix_space=False)
    tok.decoder = decoders.ByteLevel()
    trainer = trainers.BpeTrainer(vocab_size=VOCAB, min_frequency=2, special_tokens=SPECIAL,
                                  initial_alphabet=pre_tokenizers.ByteLevel.alphabet(), show_progress=False)
    lines = (text for row in train for text in [*(m['content'] for m in row['messages']), row['answer']])
    tok.train_from_iterator(lines, trainer)
    return tok


def encode_prompt(tok, messages):
    result = []
    for turn in messages:
        result.append(SPECIAL.index('<' + turn['role'] + '>'))
        result.extend(tok.encode(turn['content']).ids)
        result.append(END)
    return result + [4]


def samples(tok, group):
    data = []
    for row in group:
        prompt = encode_prompt(tok, row['messages'])
        target = tok.encode(row['answer']).ids + [END]
        if len(prompt) + max(128, len(target)) > CONTEXT:
            raise ValueError('Prompt would require truncation')
        data.append((torch.tensor((prompt + target)[:-1]),
                     torch.tensor([-100] * (len(prompt)-1) + target)))
    return data


class Block(nn.Module):
    def __init__(self):
        super().__init__()
        self.qkv = nn.Linear(WIDTH, 3 * WIDTH, bias=False)
        self.out = nn.Linear(WIDTH, WIDTH, bias=False)
        self.pre = nn.LayerNorm(WIDTH)
        self.ff = nn.Sequential(nn.LayerNorm(WIDTH), nn.Linear(WIDTH, 4 * WIDTH),
                                nn.GELU(), nn.Linear(4 * WIDTH, WIDTH), nn.Dropout(0.1))

    def forward(self, x):
        batch, length, _ = x.shape
        parts = self.qkv(self.pre(x)).view(batch, length, 3, HEADS, WIDTH // HEADS)
        q, k, v = parts.permute(2, 0, 3, 1, 4).unbind()
        context = F.scaled_dot_product_attention(q, k, v, is_causal=True)
        x = x + self.out(context.transpose(1, 2).reshape(batch, length, WIDTH))
        return x + self.ff(x)


class Decoder(nn.Module):
    def __init__(self, size):
        super().__init__()
        self.words = nn.Embedding(size, WIDTH)
        self.positions = nn.Embedding(CONTEXT, WIDTH)
        self.stack = nn.Sequential(*(Block() for _ in range(LAYERS)), nn.LayerNorm(WIDTH))
        for layer in self.modules():
            if isinstance(layer, (nn.Linear, nn.Embedding)):
                nn.init.normal_(layer.weight, std=0.02)
                if getattr(layer, 'bias', None) is not None:
                    nn.init.zeros_(layer.bias)

    def forward(self, ids, last=None):
        h = self.words(ids) + self.positions(torch.arange(ids.shape[1], device=ids.device))
        h = self.stack(h)
        if last is not None:
            h = h[torch.arange(len(ids), device=ids.device), last]
        return F.linear(h, self.words.weight)


def batches(data, size):
    for start in range(0, len(data), size):
        batch = data[start:start+size]
        def pad(k, fill):
            return nn.utils.rnn.pad_sequence([r[k] for r in batch], batch_first=True,
                                             padding_value=fill).cuda()
        yield pad(0, PAD), pad(1, -100)


def pass_loss(model, rows, opt=None):
    model.train(opt is not None)
    total, count = 0, 0
    for x, y in batches(rows, 12):
        with torch.set_grad_enabled(opt is not None), torch.autocast('cuda', dtype=torch.bfloat16):
            logits = model(x)
            loss = F.cross_entropy(logits.flatten(0, 1), y.flatten())
        if opt is not None:
            opt.zero_grad(set_to_none=True)
            loss.backward()
            nn.utils.clip_grad_norm_(model.parameters(), 1.0, error_if_nonfinite=True)
            opt.step()
        n = (y != -100).sum().item()
        total += loss.item() * n
        count += n
    return total / count


@torch.inference_mode()
def generate(model, tok, rows):
    model.eval()
    for start in range(0, len(rows), 12):
        chunk = rows[start:start+12]
        prompts = [encode_prompt(tok, r['messages']) for r in chunk]
        sizes = torch.tensor([len(p) for p in prompts], device='cuda')
        ids = torch.full((len(chunk), max(map(len, prompts))+128), PAD, device='cuda')
        for i, p in enumerate(prompts):
            ids[i, :len(p)] = torch.tensor(p, device='cuda')
        done = torch.zeros(len(chunk), dtype=torch.bool, device='cuda')
        for step in range(128):
            with torch.autocast('cuda', dtype=torch.bfloat16):
                logits = model(ids[:, :ids.shape[1]-128+step], sizes + step - 1)
            token = logits.argmax(-1)
            ids[torch.arange(len(chunk), device='cuda'), sizes + step] = token.masked_fill(done, PAD)
            done |= token.eq(END)
            if done.all():
                break
        for r, p, seq, ended in zip(chunk, prompts, ids.tolist(), done.tolist()):
            reply = tok.decode(seq[len(p):], skip_special_tokens=True).strip()
            yield dict(topic=r['topic'], lang=r['lang'], reply=reply, ended=ended)


def train(args):
    start = time.monotonic()
    torch.manual_seed(SEED)
    random.seed(SEED)
    out = args.output
    out.mkdir(parents=True, exist_ok=False)
    rows = build_course(args.survey)
    tok = tokenizer_for(rows['train'])
    settings = dict(course=True, scratch=True, survey_sha256=SHA, seed=SEED, width=WIDTH,
                    layers=LAYERS, heads=HEADS, context=CONTEXT, vocabulary=tok.get_vocab_size(),
                    batch_size=12, dropout=0.1, optimizer='AdamW', learning_rate=0.0004,
                    weight_decay=0.01, max_grad_norm=1, epochs=24, patience=4,
                    precision='fp32 with bfloat16 autocast', max_new_tokens=128,
                    sampling=False, cuda=torch.version.cuda, gpu=torch.cuda.get_device_name(),
                    selection='lowest validation loss')
    start_run(out, None, rows, settings)
    tok.save(str(out / 'tokenizer.json'))
    splits = {k: samples(tok, v) for k, v in rows.items()}
    model = Decoder(tok.get_vocab_size()).cuda()
    metrics = dict(seed=SEED, counts={k: len(v) for k, v in rows.items()},
                   parameters=sum(p.numel() for p in model.parameters()), gpu=settings['gpu'],
                   epochs=[], baseline=pass_loss(model, splits['validation']),
                   training_targets=sum((y != -100).sum().item() for _, y in splits['train']))
    print(metrics)
    # No pretrained weights. "base" is the untrained random network.
    def test(phase):
        outputs = list(generate(model, tok, rows['test']))
        write(out / (phase + '.json'), outputs)
        metrics[phase] = dict(loss=pass_loss(model, splits['test']),
                              completed=sum(r['ended'] for r in outputs), numeric_matches=0)
    test('base')
    opt = torch.optim.AdamW(model.parameters(), lr=settings['learning_rate'], weight_decay=0.01)
    best = math.inf
    for epoch in range(1, 25):
        random.shuffle(splits['train'])
        train_loss = pass_loss(model, splits['train'], opt)
        val = pass_loss(model, splits['validation'])
        metrics['epochs'].append(dict(train=train_loss, validation=val))
        if val < best:
            best = val
            metrics['selected_epoch'] = epoch
            save_file(model.state_dict(), str(out / 'weights.safetensors'))
        print(epoch, train_loss, val)
        write(out / 'metrics.json', metrics)
        if epoch - metrics['selected_epoch'] >= settings['patience']:
            break
    model.load_state_dict(load_file(str(out / 'weights.safetensors')))
    tok = Tokenizer.from_file(str(out / 'tokenizer.json'))
    test('adapted')
    metrics.update(seconds=time.monotonic()-start, peak_bytes=torch.cuda.max_memory_allocated())
    write(out / 'metrics.json', metrics)
    finish_run(out)
    print(metrics['adapted'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('survey', type=Path)
    parser.add_argument('output', type=Path)
    train(parser.parse_args())
