"""Local low-memory adaptation and batched evaluation on a fixed course."""
import argparse
from pathlib import Path
import random
import time

import torch
from peft import LoraConfig, PeftModel, get_peft_model

from chat import SEED, encode, load_base, tensors
from course import build_course
from experiment import finish_run, start_run, write
from survey import SHA

BUDGET = 320
ACCUMULATE = 2
MAX_NEW = 128


def groups(rows, budget):
    current = []
    longest = 0
    for x, y in rows:
        size = x.shape[1]
        if current and max(longest, size) * (len(current) + 1) > budget:
            yield current
            current, longest = [], 0
        current.append((x, y))
        longest = max(longest, size)
    if current:
        yield current


def batch_loss(model, batch, pad):
    length = max(x.shape[1] for x, _ in batch)
    def stack(index, fill):
        return torch.cat([torch.nn.functional.pad(pair[index], (0, length - pair[index].shape[1]),
                                                  value=fill) for pair in batch])
    x, y = stack(0, pad), stack(1, -100)
    return model(input_ids=x, attention_mask=(x != pad).long(), labels=y, use_cache=False).loss


@torch.no_grad()
def evaluate(model, rows, pad):
    model.eval()
    total, count = 0, 0
    for batch in groups(rows, 480):
        n = sum((y != -100).sum().item() for _, y in batch)
        total += batch_loss(model, batch, pad).item() * n
        count += n
    return total / count


@torch.inference_mode()
def replies(model, tok, messages):
    pad = tok.pad_token_id
    ids = [encode(tok, turns) for turns in messages]
    length = max(map(len, ids))
    if length > 2048:
        raise ValueError('Oversize input')
    x = torch.tensor([[pad] * (length-len(p)) + p for p in ids], device='cuda')
    outputs = model.generate(input_ids=x, attention_mask=(x != pad).long(),
                             max_new_tokens=MAX_NEW, do_sample=False, temperature=None,
                             top_k=None, top_p=None, pad_token_id=pad)
    for tokens in outputs[:, length:].tolist():
        yield tok.decode(tokens, skip_special_tokens=True).strip(), tok.eos_token_id in tokens


def test_phase(out, name, model, tok, rows, encoded):
    loss = evaluate(model, encoded, tok.pad_token_id)
    results = []
    for offset in range(0, len(rows), 8):
        chunk = rows[offset:offset+8]
        texts = replies(model, tok, [r['messages'] for r in chunk])
        for r, (text, ended) in zip(chunk, texts, strict=True):
            results.append(dict(topic=r['topic'], lang=r['lang'], reply=text, ended=ended))
        write(out / (name + '.json'), results)
        print(name, len(results), 'of', len(rows))
    return dict(loss=loss, completed=sum(r['ended'] for r in results), numeric_matches=0)


def train(args):
    begin = time.monotonic()
    random.seed(SEED)
    torch.manual_seed(SEED)
    out = args.output
    out.mkdir(parents=True, exist_ok=False)
    rows = build_course(args.survey)
    settings = dict(course=True, survey_sha256=SHA, seed=SEED, learning_rate=0.00003,
                    weight_decay=0.01, optimizer='AdamW', max_grad_norm=1, epochs=1,
                    precision='NF4 double quantization, bfloat16 compute', attention='sdpa',
                    train_token_budget=BUDGET, accumulation=ACCUMULATE, evaluation_batch=8,
                    max_new_tokens=MAX_NEW, max_train_tokens=384, sampling=False,
                    cuda=torch.version.cuda, gpu=torch.cuda.get_device_name(),
                    selection='single epoch candidate, no automatic promotion')
    start_run(out, args.base, rows, settings)
    tok, base = load_base(args.base, compact=True)
    encoded = {k: [tensors(tok, r) for r in split] for k, split in rows.items()}
    config = LoraConfig(r=8, lora_alpha=16, lora_dropout=0.05, target_modules=['q_proj', 'v_proj'],
                        task_type='CAUSAL_LM', bias='none')
    model = get_peft_model(base, config)
    params = [p for p in model.parameters() if p.requires_grad]
    model.print_trainable_parameters()
    metrics = dict(seed=SEED, counts={k: len(v) for k, v in rows.items()},
                   parameters=sum(p.numel() for p in params), gpu=settings['gpu'], epochs=[],
                   baseline=evaluate(model, encoded['validation'], tok.pad_token_id))
    print(metrics)
    opt = torch.optim.AdamW(params, lr=settings['learning_rate'], weight_decay=settings['weight_decay'])
    random.shuffle(encoded['train'])
    batches = list(groups(encoded['train'], BUDGET))
    log = []
    model.train()
    for i in range(0, len(batches), ACCUMULATE):
        part = batches[i:i+ACCUMULATE]
        opt.zero_grad(set_to_none=True)
        losses = []
        for batch in part:
            loss = batch_loss(model, batch, tok.pad_token_id)
            losses.append(loss.item())
            (loss / len(part)).backward()
        norm = torch.nn.utils.clip_grad_norm_(params, settings['max_grad_norm'], error_if_nonfinite=True)
        opt.step()
        log.append(dict(step=len(log)+1, loss=sum(losses)/len(part), norm=norm.item(),
                        seconds=time.monotonic()-begin, sizes=[len(b) for b in part]))
        if i % 20 == 0:
            print(i, len(batches), log[-1])
            write(out / 'steps.json', log)
    write(out / 'steps.json', log)
    val = evaluate(model, encoded['validation'], tok.pad_token_id)
    metrics['epochs'].append(dict(train=sum(e['loss'] for e in log) / len(log), validation=val))
    metrics['selected_epoch'] = 1
    print(metrics)
    write(out / 'metrics.json', metrics)
    model.save_pretrained(out / 'adapter', save_embedding_layers=False)
    del opt, model, base, loss, params
    torch.cuda.empty_cache()
    tok, base = load_base(args.base, compact=True)
    # Same base and generation settings. Evaluate without any adapter attached first.
    metrics['base'] = test_phase(out, 'base', base, tok, rows['test'], encoded['test'])
    model = PeftModel.from_pretrained(base, out / 'adapter', is_trainable=False)
    metrics['adapted'] = test_phase(out, 'adapted', model, tok, rows['test'], encoded['test'])
    metrics.update(seconds=time.monotonic()-begin, peak_bytes=torch.cuda.max_memory_allocated())
    write(out / 'metrics.json', metrics)
    finish_run(out)
    print(metrics)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('base', 'survey', 'output'):
        parser.add_argument(name, type=Path)
    train(parser.parse_args())
