"""Second selector trial. Use only practice examples to train on varied questions."""
import argparse
from collections import Counter
from pathlib import Path
import random
import re

import torch
from torch.nn import functional as F
from safetensors.torch import save_file

from experiment import digest, write
from field_selector import Selector, encode, metrics, predict, verified, vocabulary
from focused_fit import Guard
from pretrain import now

SEED = 114
TERMS = {
    'protein': ('protein', 'protein content'),
    'fat': ('fat', 'lipid', 'total fat'),
    'carbohydrate': ('carbohydrate', 'carbs', 'carbohydrates'),
    'dietary fiber': ('dietary fiber', 'fibre', 'fiber'),
    'بروتين': ('بروتين', 'بروتينات', 'البروتين', 'البروتينات'),
    'دهون': ('دهون', 'دسم', 'الدهون', 'الدسم'),
    'كربوهيدرات': ('كربوهيدرات', 'نشويات', 'الكربوهيدرات', 'النشويات'),
    'ألياف': ('ألياف', 'الياف', 'الألياف', 'الالياف'),
}

READ = (
    ('{tag}: {field}', 'خانة {tag}: {field}'),
    ('Could you get {field} for row {tag}?', 'بدي {field} تبع {tag}'),
    ('Where is the {field} value for {tag}?', 'قديش في {field} بالسطر {tag}؟'),
    ('Look at {tag} and give me {field}.', 'طلعلي {field} من {tag}'),
    ('For {tag} I only need {field} in g.', 'شو مسجل عند {tag} بخصوص {field}؟'),
    ('What does {tag} show for {field}?', 'في {field} عند الصنف {tag}؟'),
)
BLOCKED = (
    ('{field} in grams?', 'شو كمية {field}؟'),
    ('What is the zinc value for {tag}?', 'وين كمية الزنك للصنف {tag}؟'),
    ('What about sugar on line {tag}?', 'بدي سكر بالخيار {tag}'),
    ('Exclude {field} for {tag}.', 'ما بدي {field} من {tag}.'),
    ('Do not return {field} in {tag}.', 'لا تعطيني {field} بالسطر {tag}.'),
    ('Give me {field} for {tag} plus {other}.', 'قارن {field} بين {tag} و {other}'),
    ('Read {field} and {second} for row {tag}.', 'شو {field} مع {second} للصنف {tag}؟'),
    ('How much {field} in 65 grams of {tag}?', 'قديش {field} بحصة ٦٥ غرام من {tag}؟'),
    ('I used 310 g of {tag}, calculate {field} for that serving.', 'استعملت ٣١٠ غ من {tag} احسبلي {field} لهالوزن.'),
)


def expand(examples, labels, seed):
    rng = random.Random(seed)
    for (question, ar, slots), label in zip(examples, labels, strict=True):
        tag, = re.findall(r'(?<!\w)([ABأب])(?!\w)', question)
        name, = [key for key in TERMS if key in question]
        tags = ('AB', 'أب')[ar]
        other = tags[1-tags.index(tag)]
        second = ('protein', 'بروتين')[ar] if name == ('fat', 'دهون')[ar] else ('fat', 'دهون')[ar]
        yield (question, ar, slots), label
        for forms, target, field in [(READ, label, name), (READ, label, rng.choice(TERMS[name])),
                                     (BLOCKED, 4, rng.choice(TERMS[name]))]:
            text = rng.choice(forms)[ar].format(tag=tag, field=field, other=other, second=second)
            yield (text, ar, slots), target


def fit(folder, audit, output):
    guard = Guard(output)
    guard.wait()
    torch.manual_seed(SEED)
    torch.set_num_threads(1)
    output.mkdir(parents=True, exist_ok=False)
    data, _, labels = verified(folder, audit, 'practice')
    examples, targets = zip(*expand(data, labels, SEED))
    vocab = vocabulary(examples)
    x, keys = encode(examples, vocab)
    y = torch.tensor(targets)
    seen = sorted({q for q, _, _ in examples})
    write(output/'wording.json', seen)
    del data, examples
    dev = verified(folder, audit, 'development')
    inputs = encode(dev[0], vocab)
    model = Selector(len(vocab)+2)
    # Words outside the training vocabulary contribute no random evidence.
    with torch.no_grad():
        model.embed.weight[1].zero_()
    cfg = dict(seed=SEED, started=now(), train=len(y), development=len(dev[0]), passes=8,
               batch=512, lr=0.003, vocab=vocab, audit=digest(audit), version=str(torch.__version__),
               parameters=sum(p.numel() for p in model.parameters()), labels=dict(Counter(targets)),
               code=digest(Path(__file__).with_name('field_selector.py')), recipe=digest(Path(__file__)),
               wording=digest(output/'wording.json'))
    write(output/'settings.json', cfg)
    opt = torch.optim.AdamW(model.parameters(), lr=cfg['lr'], weight_decay=0.01)
    order = list(range(len(y)))
    rng = random.Random(SEED)
    history = []
    for epoch in range(cfg['passes']):
        rng.shuffle(order)
        model.train()
        total = 0.
        for start in range(0, len(order), cfg['batch']):
            guard.wait()
            idx = order[start:start+cfg['batch']]
            opt.zero_grad(set_to_none=True)
            loss = F.cross_entropy(model(x[idx], keys[idx]), y[idx])
            if not torch.isfinite(loss):
                raise ValueError('Invalid loss')
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1., error_if_nonfinite=True)
            opt.step()
            total += loss.item()*len(idx)
        scores = metrics(*dev, predict(model, inputs))
        history.append(dict(epoch=epoch+1, loss=total/len(order), scores=scores))
        print(epoch+1, scores['all'])
    save_file(model.state_dict(), str(output/'weights.safetensors'))
    write(output/'report.json', dict(history=history, end=now(), settings=digest(output/'settings.json'),
          weights=digest(output/'weights.safetensors')))
    print(digest(output/'report.json'))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('folder', 'audit', 'output'):
        parser.add_argument(name, type=Path)
    fit(**vars(parser.parse_args()))
