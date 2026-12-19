"""Train and evaluate a local cooking conversation adapter."""
import argparse
import json
import math
import random
import re
import time
from pathlib import Path

import torch
from peft import LoraConfig, PeftModel, get_peft_model
from transformers import AutoModelForCausalLM, AutoTokenizer

from dialogues import datasets
from experiment import finish_run, start_run, write

SEED = 47


def load_base(path, compact=False):
    options = {}
    if compact:
        from transformers import BitsAndBytesConfig
        options['quantization_config'] = BitsAndBytesConfig(
            load_in_4bit=True, bnb_4bit_quant_type='nf4', bnb_4bit_use_double_quant=True,
            bnb_4bit_compute_dtype=torch.bfloat16)
    tokenizer = AutoTokenizer.from_pretrained(path, local_files_only=True)
    model = AutoModelForCausalLM.from_pretrained(
        path, local_files_only=True, use_safetensors=True, dtype=torch.bfloat16,
        device_map={'': 0}, attn_implementation='sdpa', **options)
    return tokenizer, model


def encode(tokenizer, messages):
    return tokenizer.apply_chat_template(messages, add_generation_prompt=True,
                                         enable_thinking=False, tokenize=True)


def tensors(tokenizer, row):
    prompt = encode(tokenizer, row['messages'])
    target = tokenizer.encode(row['answer'], add_special_tokens=False) + [tokenizer.eos_token_id]
    assert len(prompt) + len(target) <= 384
    return (torch.tensor([prompt + target], device='cuda'),
            torch.tensor([[-100] * len(prompt) + target], device='cuda'))


@torch.inference_mode()
def generate(model, tokenizer, messages, limit=112):
    x = torch.tensor([encode(tokenizer, messages)], device='cuda')
    if x.shape[1] > 2048:
        raise ValueError('conversation too long')
    ids = model.generate(input_ids=x, attention_mask=torch.ones_like(x),
                         max_new_tokens=limit, do_sample=False, top_p=None, top_k=None,
                         temperature=None, pad_token_id=tokenizer.pad_token_id)[0, x.shape[1]:]
    return tokenizer.decode(ids, skip_special_tokens=True).strip(), bool(ids[-1] == tokenizer.eos_token_id)


@torch.no_grad()
def evaluate(model, data):
    model.eval()
    loss, count = 0, 0
    for x, y in data:
        n = int((y != -100).sum())
        loss += model(input_ids=x, labels=y, use_cache=False).loss.item() * n
        count += n
    return loss / count


def main(args):
    start = time.monotonic()
    torch.manual_seed(SEED)
    random.seed(SEED)
    out = args.output
    out.mkdir(parents=True, exist_ok=False)
    rows = datasets(args.conversation)
    lr = 0.00005 if args.conversation else 0.0001
    start_run(out, args.base, rows, dict(
        conversation_only=args.conversation, seed=SEED, learning_rate=lr,
        optimizer='AdamW', weight_decay=0.01, max_grad_norm=1.0,
        precision='bfloat16', attention='sdpa', epochs=2, accumulation=4,
        batch_size=1, max_train_tokens=384, max_new_tokens=112,
        sampling=False, thinking=False, cuda=torch.version.cuda,
        gpu=torch.cuda.get_device_name(), selection='lowest validation loss'))
    tok, base = load_base(args.base)
    data = {k: [tensors(tok, r) for r in group] for k, group in rows.items()}
    config = LoraConfig(r=8, lora_alpha=16, target_modules=['q_proj', 'v_proj'],
                        lora_dropout=0.05, task_type='CAUSAL_LM', bias='none')
    model = get_peft_model(base, config)
    model.print_trainable_parameters()
    params = [p for p in model.parameters() if p.requires_grad]
    metrics = dict(seed=SEED, counts={k: len(v) for k, v in data.items()},
                   parameters=sum(p.numel() for p in params), gpu=torch.cuda.get_device_name(),
                   epochs=[], baseline=evaluate(model, data['validation']))
    print(metrics)
    opt = torch.optim.AdamW(params, lr=lr, weight_decay=0.01)
    best = math.inf
    for epoch in range(2):
        model.train()
        train = data['train']
        random.shuffle(train)
        losses = []
        for offset in range(0, len(train), 4):
            batch = train[offset:offset+4]
            opt.zero_grad(set_to_none=True)
            for x, y in batch:
                loss = model(input_ids=x, labels=y, use_cache=False).loss
                losses.append(loss.item())
                (loss / len(batch)).backward()
            torch.nn.utils.clip_grad_norm_(params, 1.0, error_if_nonfinite=True)
            opt.step()
            if offset % 40 == 0:
                print(epoch, offset, sum(losses)/len(losses))
        val = evaluate(model, data['validation'])
        metrics['epochs'].append(dict(train=sum(losses)/len(losses), validation=val))
        if val < best:
            best = val
            metrics['selected_epoch'] = epoch + 1
            model.save_pretrained(out / 'adapter', save_embedding_layers=False)
        print(metrics)
        write(out / 'metrics.json', metrics)
    # Reload from disk with a fresh base to test the saved artifact in isolation.
    del opt, params, loss, model, base
    torch.cuda.empty_cache()
    tok, base = load_base(args.base)
    model = PeftModel.from_pretrained(base, out / 'adapter', is_trainable=False)
    for phase in ('base', 'adapted'):
        if phase == 'base':
            model.disable_adapter_layers()
        else:
            model.enable_adapter_layers()
        results = []
        score = dict(loss=evaluate(model, data['test']))
        for row in rows['test']:
            reply, ended = generate(model, tok, row['messages'])
            result = dict(lang=row['lang'], topic=row['topic'], reply=reply, ended=ended)
            if 'value' in row:
                numbers = set(re.findall(r'\d+(?:\.\d+)?', reply.replace(',', '.')))
                result['match'] = ended and numbers == {'100', row['value']}
            results.append(result)
            write(out / f'{phase}.json', results)
        score.update(numeric_matches=sum(r.get('match', False) for r in results),
                     completed=sum(r['ended'] for r in results))
        metrics[phase] = score
        print(phase, score)
    metrics.update(seconds=time.monotonic()-start, peak_bytes=torch.cuda.max_memory_allocated())
    write(out / 'metrics.json', metrics)
    finish_run(out)
    print(metrics)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--conversation', action='store_true')
    parser.add_argument('base', type=Path)
    parser.add_argument('output', type=Path)
    main(parser.parse_args())
