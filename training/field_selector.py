"""Learn to select a visible measurement or abstain. Never generate a numeric value."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path
import random
import re

import torch
from torch import nn
from torch.nn import functional as F
from safetensors.torch import save_file

from dialogues import SYSTEM
from experiment import digest, read, write
from focused_fit import Guard
from measurement_audit import FIELDS
from pretrain import now

SEED = 92
EPOCHS = 8
UNKNOWN = ('unavailable', 'غير مذكور')


def parse(messages):
    system, request = messages
    if system['role'] != 'system' or request['role'] != 'user':
        raise ValueError('Unexpected roles')
    prompt, title, first, second = system['content'].splitlines()
    if prompt != SYSTEM:
        raise ValueError('Different system prompt')
    language = ('USDA per 100 g', 'USDA لكل 100 غ').index(title)
    tags, unit = ('AB', 'أب')[language], ('g', 'غ')[language]
    slots, sources = [], set()
    for line in (first, second):
        tag, name, source, a, b = line.split(' | ')
        if (tag not in tags or not name or not re.fullmatch(r'FDC [0-9]{6}', source)
                or source in sources or (slots and tag == slots[0][0])):
            raise ValueError('Ambiguous record')
        sources.add(source)
        for text in (a, b):
            label, value, measure = text.rsplit(' ', 2)
            if (label not in FIELDS[language] or unit != measure
                    or not re.fullmatch(r'[0-9]{1,3}(?:\.[0-9]+)?', value)
                    or float(value) > 100 or any(s[:2] == (tag, label) for s in slots)):
                raise ValueError('Invalid measurement')
            slots.append((tag, label, text[len(label)+1:]+' '+source))
    return request['content'], language, slots


def label(row, language, slots):
    # Training annotations identify the field even when two quantities coincide.
    if row['hidden']:
        if row['answer'] != UNKNOWN[language]:
            raise ValueError('Changed abstention')
        return 4
    matches = [i for i, (_, name, answer) in enumerate(slots)
               if row['answer'] == answer and FIELDS[language][name] == row['nutrient']]
    if len(matches) != 1:
        raise ValueError('Unmatched visible target')
    return matches[0]


def words(text):
    return re.findall(r'\w+', text.lower())


def encode(examples, vocab):
    # Only the question, option letters and names of displayed fields are inputs.
    # No food IDs, quantities, topic tags or annotations enter the network.
    questions, keys = [], []
    for question, _, slots in examples:
        questions.append(words(question))
        keys.extend(words(tag+' '+name) for tag, name, _ in slots)
    def padded(parts):
        ids = [[vocab.get(word, 1) for word in part] for part in parts]
        width = max(map(len, ids))
        return torch.tensor([s+[0]*(width-len(s)) for s in ids], dtype=torch.long)
    return padded(questions), padded(keys).view(len(examples), 4, -1)


def vocabulary(examples):
    terms = set()
    for question, _, slots in examples:
        terms.update(words(question))
        for tag, name, _ in slots:
            terms.update(words(tag+' '+name))
    return {term: i+2 for i, term in enumerate(sorted(terms))}


class Selector(nn.Module):
    def __init__(self, size, width=32):
        super().__init__()
        self.embed = nn.Embedding(size, width, padding_idx=0)
        self.question = nn.Linear(width, width)
        self.field = nn.Linear(width, width)
        self.missing = nn.Parameter(torch.zeros(()))

    def forward(self, questions, keys):
        query = self.question(self.embed(questions).sum(1))
        fields = self.field(self.embed(keys).sum(2))
        scores = (fields*query[:, None]).sum(-1) / query.size(-1)**0.5
        return torch.cat([scores, self.missing.expand(len(scores), 1)], dim=-1)


def copy_answer(example, index):
    _, language, slots = example
    if index == 4:
        return UNKNOWN[language]
    if not 0 <= index < 4:
        raise ValueError('Invalid pointer')
    return slots[index][2]


def metrics(examples, answers, expected, indices):
    result = defaultdict(Counter)
    for data, gold, target, index in zip(examples, answers, expected, indices, strict=True):
        prediction = copy_answer(data, index)
        for group in ('all', ('en', 'ar')[data[1]]):
            stats = result[group]
            stats['total'] += 1
            stats['right_slot'] += index == target
            stats['right_text'] += prediction == gold
            stats['hidden'] += target == 4
            stats['false_value'] += target == 4 and index != 4
            stats['false_abstention'] += target != 4 and index == 4
    return dict(result)


@torch.no_grad()
def predict(model, inputs):
    model.eval()
    scores = model(*inputs)
    if not torch.isfinite(scores).all():
        raise ValueError('Nonfinite scores')
    return scores.argmax(1).tolist()


def verified(folder, audit, name):
    info = read(folder/'manifest.json')
    review = read(audit)
    if (review['manifest'] != digest(folder/'manifest.json')
            or review['code'] != digest(Path(__file__).with_name('measurement_audit.py'))
            or digest(folder/(name+'.json')) != info['splits'][name]['sha256']):
        raise ValueError('Unverified archive or split')
    rows = read(folder/(name+'.json'))
    if len(rows) != review['stats'][name]['rows']:
        raise ValueError('Wrong split size')
    data = [parse(row['messages']) for row in rows]
    labels = [label(row, ar, slots) for row, (_, ar, slots) in zip(rows, data, strict=True)]
    return data, [r['answer'] for r in rows], labels


def train(folder, audit, output):
    torch.manual_seed(SEED)
    torch.set_num_threads(1)
    output.mkdir(parents=True, exist_ok=False)
    guard = Guard(output)
    guard.wait()
    train_data, _, train_ids = verified(folder, audit, 'practice')
    vocab = vocabulary(train_data)
    x, keys = encode(train_data, vocab)
    y = torch.tensor(train_ids)
    del train_data
    dev = verified(folder, audit, 'development')
    inputs = encode(dev[0], vocab)
    model = Selector(len(vocab)+2)
    config = dict(seed=SEED, passes=EPOCHS, started=now(), batch=256, lr=0.005,
                  train=len(y), development=len(dev[0]), audit=digest(audit),
                  vocab=vocab, parameters=sum(p.numel() for p in model.parameters()),
                  code=digest(Path(__file__)), version=str(torch.__version__))
    write(output/'settings.json', config)
    initial = metrics(*dev, predict(model, inputs))
    absent = metrics(*dev, [4]*len(dev[0]))
    fixed = metrics(*dev, [0]*len(dev[0]))
    opt = torch.optim.AdamW(model.parameters(), lr=config['lr'], weight_decay=0.01)
    rng = random.Random(SEED)
    indices = list(range(len(y)))
    history = []
    for epoch in range(EPOCHS):
        model.train()
        rng.shuffle(indices)
        total = 0.
        for start in range(0, len(y), config['batch']):
            guard.wait()
            idx = indices[start:start+config['batch']]
            opt.zero_grad(set_to_none=True)
            loss = F.cross_entropy(model(x[idx], keys[idx]), y[idx])
            if not torch.isfinite(loss):
                raise ValueError('Nonfinite loss')
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1., error_if_nonfinite=True)
            opt.step()
            total += loss.item()*len(idx)
        scores = metrics(*dev, predict(model, inputs))
        history.append(dict(epoch=epoch+1, loss=total/len(y), scores=scores))
        print(epoch+1, scores['all'])
    save_file(model.state_dict(), str(output/'weights.safetensors'))
    write(output/'report.json', dict(initial=initial, always_missing=absent, first_slot=fixed,
          history=history, end=now(), weights=digest(output/'weights.safetensors'),
          settings=digest(output/'settings.json')))
    print(digest(output/'report.json'))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('folder', 'audit', 'output'):
        parser.add_argument(name, type=Path)
    train(**vars(parser.parse_args()))
