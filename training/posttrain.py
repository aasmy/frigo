"""Private bilingual instruction training and paired generation audit."""
import argparse
from contextlib import nullcontext
import math
from pathlib import Path
import random
import re
import shutil
import time

from safetensors.torch import load_file, save_file
import torch
from torch.nn import functional as F
from tokenizers import Tokenizer

from decoder import LanguageModel, Shape
from experiment import digest, read, write
from pretrain import SEED, append, atomic, cooling_delay, now, temperature

ROLE = {'system': 2, 'user': 3, 'assistant': 4}
LIMIT = 128


def load_course(path):
    manifest = read(path/'manifest.json')
    rows = {}
    for split in ('train', 'validation', 'test', 'blind'):
        file = path/(split+'.json')
        if digest(file) != manifest['splits'][split]['sha256']:
            raise ValueError('Changed split '+split)
        rows[split] = read(file)
        if len(rows[split]) != manifest['splits'][split]['total']:
            raise ValueError('Wrong row count')
    if any(row['answer'] for row in rows['blind']):
        raise ValueError('Blind targets must be empty')
    return rows, manifest


def own_prompt(tok, messages):
    ids = []
    for m in messages:
        content = tok.encode(m['content']).ids
        if any(i < 5 for i in content):
            raise ValueError('Reserved role in content')
        ids.extend([ROLE[m['role']], *content, 1])
    return ids+[4]


def encode_turn(tok, row, own):
    if own:
        prompt = own_prompt(tok, row['messages'])
        answer = tok.encode(row['answer']).ids + [1]
        if any(i < 5 for i in answer[:-1]):
            raise ValueError('Reserved token in answer')
    else:
        from chat import encode
        prompt = encode(tok, row['messages'])
        answer = tok.encode(row['answer'], add_special_tokens=False) + [tok.eos_token_id]
    if not row['answer'] or len(prompt)+len(answer) > 384:
        raise ValueError('Invalid supervised turn length')
    return prompt + answer, [-100]*len(prompt) + answer


def batches(data, budget):
    batch, longest = [], 0
    for row in data:
        size = len(row[0])
        if batch and max(size, longest)*(len(batch)+1) > budget:
            yield batch
            batch, longest = [], 0
        batch.append(row)
        longest = max(size, longest)
    if batch:
        yield batch


def supervised(batch):
    return sum(len(row[1])-row[1].count(-100) for row in batch)


def loss_on(model, batch, pad, own, device='cuda'):
    length = max(len(x) for x, _ in batch)

    def stack(index, fill):
        return torch.tensor([r[index]+[fill]*(length-len(r[index])) for r in batch], device=device)

    x, y = stack(0, pad), stack(1, -100)
    if not own:
        return model(input_ids=x, labels=y, attention_mask=x.ne(pad).long(), use_cache=False).loss
    with torch.autocast('cuda', dtype=torch.bfloat16) if device == 'cuda' else nullcontext():
        logits = model(x[:, :-1])
        return F.cross_entropy(logits.flatten(0, 1), y[:, 1:].reshape(-1))


class Pace:
    def __init__(self, out):
        self.out, self.next_probe, self.delay = out, 0, 0.15
        self.heat = None

    def wait(self):
        if (self.out/'PAUSE').exists():
            raise InterruptedError('Manual stop requested')
        if time.monotonic() >= self.next_probe:
            self.heat = temperature()
            self.delay = cooling_delay(self.delay, self.heat)
            self.next_probe = time.monotonic() + 8
            if self.heat is None or not math.isfinite(self.heat) or self.heat >= 86:
                raise InterruptedError('Missing temperature or thermal limit')
        # Generation can hold the device for much longer than one training
        # update. Cool between batches until there is adequate headroom.
        if self.heat >= 81:
            for _ in range(30):
                time.sleep(2)
                self.heat = temperature()
                if self.heat is None or not math.isfinite(self.heat) or self.heat >= 86:
                    raise InterruptedError('Missing temperature or thermal limit')
                if self.heat < 76:
                    break
            else:
                raise InterruptedError('Device did not cool')
        time.sleep(self.delay)


@torch.inference_mode()
def evaluate(model, data, pad, own, pace):
    model.eval()
    total = 0
    for batch in batches(data, 1536 if own else 384):
        pace.wait()
        total += loss_on(model, batch, pad, own).item()*supervised(batch)
    return total/supervised(data)


@torch.inference_mode()
def own_reply(model, tok, messages, device='cuda'):
    prompt = own_prompt(tok, messages)
    budget = min(LIMIT, model.cfg.context-len(prompt))
    if budget <= 0:
        return '', False, 0
    x = torch.tensor([prompt], device=device)
    result = []
    with torch.autocast('cuda', dtype=torch.bfloat16) if device == 'cuda' else nullcontext():
        for _ in range(budget):
            index = model(x, last=True)[0, 0].argmax().item()
            if index < 5:
                return tok.decode(result).strip(), index == 1, budget
            result.append(index)
            x = torch.cat((x, x.new_tensor([[index]])), dim=1)
    return tok.decode(result).strip(), False, budget


def grade(row, answer, ended, budget):
    text = answer.strip()
    record = dict(lang=row['lang'], topic=row['topic'], reply=text, ended=ended,
                  budget=budget, exact=bool(row['answer']) and ended and text == row['answer'])
    if row['topic'] == 'comparison':
        # Require the choice, full name, value, unit and basis. Flag extra
        # numbers or both choices for review instead of awarding a match.
        match = re.match(r'^(?:الخيار\s+)?([AB])\s*\((.+?)\)', row['answer'])
        title = match[2]
        number = re.compile(r'(?<!\w)\d+(?:\.\d+)?(?!\w)')
        record['comparison_fields'] = bool(ended and re.match(
            r'^(?:الخيار\s+)?'+row['choice']+r'\b', text) and title in text
            and row['quantity'] in text and re.search(r'\b100\s*(?:g|غ)\b', text)
            and number.findall(text) == number.findall(row['answer'])
            and not re.search(r'\b'+('B' if row['choice'] == 'A' else 'A')+r'\b', text))
    return record


def summarize(results):
    comparisons = [r for r in results if 'comparison_fields' in r]
    return dict(total=len(results), ended=sum(r['ended'] for r in results),
                blank=sum(not r['reply'] for r in results),
                shorter_budget=sum(r['budget'] < LIMIT for r in results),
                exact=sum(r['exact'] for r in results), comparisons=len(comparisons),
                comparison_fields=sum(r['comparison_fields'] for r in comparisons))


def generate(model, tok, rows, own, path, pace):
    model.eval()
    responses = []
    width = 1 if own else 4
    for i in range(0, len(rows), width):
        if not own:
            pace.next_probe = 0
        pace.wait()
        chunk = rows[i:i+width]
        if own:
            answers = [own_reply(model, tok, chunk[0]['messages'])]
        else:
            from adapt import replies
            answers = [(answer, ended, LIMIT) for answer, ended in
                       replies(model, tok, [r['messages'] for r in chunk])]
        for row, reply in zip(chunk, answers, strict=True):
            responses.append(grade(row, *reply))
        atomic(path, responses)
        if len(responses) % 12 == 0:
            print(path.name, len(responses), flush=True)
    return dict(all=summarize(responses), **{
        lang: summarize([r for r in responses if r['lang'] == lang]) for lang in ('ar', 'en')})


def verify_base(args, manifest):
    if args.own:
        result = read(args.own/'result.json')
        if (result['status'] not in ('finished', 'early-stop') or not result['best_step']
                or digest(args.own/'best.safetensors') != result['best_sha256']
                or digest(args.own/'tokenizer.json') != manifest['vocabulary']):
            raise ValueError('Unfinished or inconsistent language checkpoint')
        return {'best.safetensors': result['best_sha256'], 'tokenizer.json': manifest['vocabulary']}
    files = read(args.reference)['base_files']
    if not any(name.endswith('.safetensors') for name in files):
        raise ValueError('Missing reference weights')
    for name, expected in files.items():
        if Path(name).name != name or digest(args.base/name) != expected:
            raise ValueError('Different base file '+name)
    return files


def initialize(args):
    if args.own:
        tok = Tokenizer.from_file(str(args.own/'tokenizer.json'))
        model = LanguageModel(Shape())
        model.load_state_dict(load_file(str(args.own/'best.safetensors')))
        return tok, model.cuda(), 0
    from chat import load_base
    tok, model = load_base(args.base, compact=True)
    return tok, model, tok.pad_token_id


def fit(model, data, own, pad, pace, out, settings):
    if not own:
        from peft import LoraConfig, get_peft_model
        model = get_peft_model(model, LoraConfig(r=8, lora_alpha=16, lora_dropout=0.05,
            target_modules=['q_proj', 'v_proj'], task_type='CAUSAL_LM', bias='none'))
    params = [p for p in model.parameters() if p.requires_grad]
    opt = torch.optim.AdamW(params, lr=settings['lr'], weight_decay=0.01)
    rng = random.Random(SEED)
    log, best, selected = [], math.inf, None
    for epoch in range(1, settings['epochs']+1):
        model.train()
        rng.shuffle(data['train'])
        parts = list(batches(data['train'], settings['budget']))
        total = count = 0
        accumulation = settings['accumulation']
        for i in range(0, len(parts), accumulation):
            pace.wait()
            group = parts[i:i+accumulation]
            size = sum(map(supervised, group))
            opt.zero_grad(set_to_none=True)
            value = 0
            for batch in group:
                loss = loss_on(model, batch, pad, own) * (supervised(batch)/size)
                value += loss.item()
                loss.backward()
            norm = torch.nn.utils.clip_grad_norm_(params, 1, error_if_nonfinite=True)
            opt.step()
            count += size
            total += value*size
            event = dict(epoch=epoch, batch=i, batches=len(parts), utc=now(), loss=value,
                         gradient_norm=norm.item(), targets=size, temperature_c=pace.heat)
            append(out/'updates.jsonl', event)
            if i % 20 == 0:
                print(event, flush=True)
        validation = evaluate(model, data['validation'], pad, own, pace)
        if not math.isfinite(validation):
            raise ArithmeticError('Nonfinite validation')
        log.append(dict(epoch=epoch, train=total/count, validation=validation))
        atomic(out/'epochs.json', log)
        if validation < best:
            best, selected = validation, epoch
            if own:
                save_file(model.state_dict(), str(out/'candidate.safetensors'))
            else:
                model.save_pretrained(out/'adapter', save_embedding_layers=False)
        else:
            break
    if own:
        model.load_state_dict(load_file(str(out/'candidate.safetensors')))
    return model, dict(parameters=sum(p.numel() for p in params), epochs=log, selected=selected)


def train(args):
    start = time.monotonic()
    torch.manual_seed(SEED)
    torch.set_num_threads(4)
    own, out = bool(args.own), args.output
    rows, manifest = load_course(args.course)
    hashes = verify_base(args, manifest)
    out.mkdir(parents=True, exist_ok=False)
    pace = Pace(out)
    settings = dict(start=now(), seed=SEED, track='own' if own else 'adapter',
                    base=hashes, course=digest(args.course/'manifest.json'),
                    epochs=4 if own else 1, accumulation=2, budget=1536 if own else 320,
                    lr=0.00008 if own else 0.000015, limit=LIMIT,
                    device=torch.cuda.get_device_name(), version=str(torch.__version__))
    write(out/'settings.json', settings)
    for name in ('posttrain.py', 'decoder.py', 'pretrain.py', 'adapt.py', 'chat.py', 'experiment.py'):
        shutil.copyfile(Path(__file__).with_name(name), out/name)
    tok, model, pad = initialize(args)
    data = {key: [encode_turn(tok, row, own) for row in rows[key]]
            for key in ('train', 'validation', 'test')}
    stats = dict(counts={k: len(v) for k, v in rows.items()})
    for phase in ('before', 'after'):
        if phase == 'after':
            model, stats['fit'] = fit(model, data, own, pad, pace, out, settings)
        stats[phase] = {'validation_loss': evaluate(model, data['validation'], pad, own, pace),
                        'test_loss': evaluate(model, data['test'], pad, own, pace)}
        for split in ('test', 'blind'):
            stats[phase][split] = generate(model, tok, rows[split], own,
                                           out/f'{phase}-{split}.json', pace)
        atomic(out/'metrics.json', stats)
        print(phase, stats[phase])
    stats.update(finished=now(), elapsed=time.monotonic()-start,
                 peak_bytes=torch.cuda.max_memory_allocated())
    atomic(out/'metrics.json', stats)
    write(out/'hashes.json', {str(p.relative_to(out)): digest(p)
                              for p in sorted(out.rglob('*')) if p.is_file()})


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('course', type=Path)
    parser.add_argument('output', type=Path)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument('--own', type=Path)
    source.add_argument('--base', type=Path)
    parser.add_argument('--reference', type=Path)
    args = parser.parse_args()
    if args.base and not args.reference:
        parser.error('A previous base file manifest is required')
    train(args)
