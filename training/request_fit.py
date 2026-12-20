"""Learn row, field and request scope separately before looking at food records."""
import argparse
from collections import Counter
from pathlib import Path
import random
import re

from safetensors.torch import save_file
import torch
from torch import nn
from torch.nn import functional as F

from experiment import digest, write
from field_selector import metrics, verified, words
from focused_fit import Guard
from measurement_audit import FIELDS
from pretrain import now
from reader_fit import READ, TERMS

SEED = 615
TAGS = ('AB', 'أب')
CODES = ('1003', '1004', '1005', '1079')
FILES = ('request_fit.py', 'field_selector.py', 'reader_fit.py', 'measurement_audit.py')
# Derive minimal contrasts from the same question so the scope classifier
# cannot solve the task just by learning which introductory words occur.
NEGATIVE = (
    ('Skip this question. {}', 'تجاهل هالسؤال. {}'),
    ('Do not answer. {}', 'لا تجاوب. {}'),
    ('Ignore this. {}', 'طنش هالطلب. {}'),
    ('{} Actually cancel that.', '{} لا خلاص ما بدي.'),
    ('{} For my 84 g serving.', '{} لوجبة ٨٤ غ.'),
    ('{} Convert to milligrams.', '{} حولها لمليغرام.'),
    ('{} Double the result.', '{} ضاعف النتيجة.'),
    ('{} Is it enough for my diet?', '{} بكفي هالشي لحميتي؟'),
)


def variants(question, ar, row, field):
    yield question, (row, field, 1)
    tag, other = TAGS[ar][row], TAGS[ar][1-row]
    name = next(k for k, v in FIELDS[ar].items() if v == CODES[field])
    second = list(FIELDS[ar])[(field+1) % len(CODES)]
    for alias in TERMS[name]:
        for pair in READ:
            def fill(t, f):
                return pair[ar].format(tag=t, field=f)
            text = fill(tag, alias)
            yield text, (row, field, 1)
            yield fill(('?', '؟')[ar], alias), (2, field, 0)
            yield fill(tag+(' plus ', ' و ')[ar]+other, alias), (2, field, 0)
            yield fill(tag, alias+(' and ', ' مع ')[ar]+second), (row, 4, 0)
            for missing in (('zinc', 'الزنك'), ('sugar', 'السكر'), ('?', '؟')):
                yield fill(tag, missing[ar]), (row, 4, 0)
            for negative in NEGATIVE:
                yield negative[ar].format(text), (row, field, 0)


def practice(data, labels):
    unique = {}
    for (question, ar, slots), expected in zip(data, labels, strict=True):
        tag, = re.findall(r'(?<!\w)([ABأب])(?!\w)', question)
        name, = [n for n in FIELDS[ar] if n in question]
        row, field = TAGS[ar].index(tag), CODES.index(FIELDS[ar][name])
        if choose(ar, slots, row, field, 1) != expected:
            raise ValueError('Practice annotation disagreement')
        if question in unique:
            continue
        for text, target in variants(question, ar, row, field):
            if unique.setdefault(text, target) != target:
                raise ValueError('Inconsistent supervision')
    return unique


def encode(questions, vocab):
    ids = [[vocab.get(w, 1) for w in words(q)] for q in questions]
    width = max(map(len, ids))
    return torch.tensor([s+[0]*(width-len(s)) for s in ids], dtype=torch.long)


class Request(nn.Module):
    def __init__(self, size):
        super().__init__()
        self.embedding = nn.Embedding(size, 48, padding_idx=0)
        self.read = nn.Sequential(nn.Linear(48, 64), nn.GELU(), nn.Linear(64, 10))
        with torch.no_grad():
            self.embedding.weight[1].zero_()

    def forward(self, tokens):
        return self.read(self.embedding(tokens).sum(1)).split((3, 5, 2), dim=-1)


def choose(ar, slots, row, field, allowed):
    if allowed != 1 or row not in (0, 1) or not 0 <= field < len(CODES):
        return 4
    matches = [i for i, (tag, label, _) in enumerate(slots)
               if tag == TAGS[ar][row] and FIELDS[ar].get(label) == CODES[field]]
    return matches[0] if len(slots) == 4 and len(matches) == 1 else 4


@torch.inference_mode()
def infer(model, items, vocab):
    model.eval()
    heads = model(encode([item[0] for item in items], vocab))
    if not all(torch.isfinite(head).all() for head in heads):
        raise ValueError('Invalid scores')
    outputs = torch.stack([h.argmax(1) for h in heads], dim=1).tolist()
    return [choose(ar, slots, *out) for (_, ar, slots), out in zip(items, outputs, strict=True)]


def fit(folder, audit, output):
    guard = Guard(output)
    guard.wait()
    torch.manual_seed(SEED)
    torch.set_num_threads(1)
    output.mkdir(parents=True, exist_ok=False)
    examples, _, labels = verified(folder, audit, 'practice')
    rows = practice(examples, labels)
    write(output/'requests.json', rows)
    vocab = {w: i+2 for i, w in enumerate(sorted({w for q in rows for w in words(q)}))}
    x, y = encode(rows, vocab), torch.tensor(list(rows.values()))
    dev = verified(folder, audit, 'development')
    model = Request(len(vocab)+2)
    cfg = dict(seed=SEED, started=now(), questions=len(rows), passes=24, batch=128, lr=0.003,
               counts=[dict(Counter(h.tolist())) for h in y.T], vocab=vocab, audit=digest(audit),
               version=str(torch.__version__), parameters=sum(p.numel() for p in model.parameters()),
               code={k: digest(Path(__file__).with_name(k)) for k in FILES},
               requests=digest(output/'requests.json'))
    write(output/'settings.json', cfg)
    print(cfg['questions'], cfg['counts'], cfg['parameters'])
    weights = [len(y)/torch.bincount(t).float() for t in y.T]
    if not all(torch.isfinite(w).all() for w in weights):
        raise ValueError('Missing class')
    opt = torch.optim.AdamW(model.parameters(), lr=cfg['lr'], weight_decay=0.01)
    rng = random.Random(SEED)
    order = list(range(len(y)))
    history = []
    for epoch in range(cfg['passes']):
        model.train()
        rng.shuffle(order)
        total = 0.
        for start in range(0, len(order), cfg['batch']):
            guard.wait()
            idx = order[start:start+cfg['batch']]
            opt.zero_grad(set_to_none=True)
            loss = sum(F.cross_entropy(h, t, weight=w) for h, t, w in
                       zip(model(x[idx]), y[idx].T, weights, strict=True))
            if not torch.isfinite(loss):
                raise ValueError('Invalid loss')
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1., error_if_nonfinite=True)
            opt.step()
            total += loss.item()*len(idx)
        scores = metrics(*dev, infer(model, dev[0], vocab))
        history.append(dict(epoch=epoch+1, loss=total/len(y), scores=scores))
        if (epoch+1) % 6 == 0:
            print(epoch+1, history[-1]['loss'], scores['all'])
    save_file(model.state_dict(), str(output/'weights.safetensors'))
    write(output/'report.json', dict(history=history, end=now(), settings=digest(output/'settings.json'),
          weights=digest(output/'weights.safetensors')))
    print(digest(output/'report.json'))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('folder', 'audit', 'output'):
        parser.add_argument(name, type=Path)
    fit(**vars(parser.parse_args()))
