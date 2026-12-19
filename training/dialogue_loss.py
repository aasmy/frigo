"""Compare complete development conversations using only answer targets."""
import argparse
import math
from pathlib import Path
import statistics

from experiment import digest, read, write
from learning_curve import audit


def turns(ids):
    if not ids or ids[0] != 3:
        raise ValueError('Expected a user question')
    starts = [i for i, index in enumerate(ids) if index == 3] + [len(ids)]
    for start, end in zip(starts, starts[1:]):
        part = ids[start:end]
        if [i for i in part if i < 5] != [3, 1, 4, 1]:
            raise ValueError('Unexpected conversation format')
        cut = part.index(4)+1
        if cut < 4 or part[cut-2] != 1 or part[-1] != 1 or len(part) <= cut+1:
            raise ValueError('Missing question, response or end marker')
        yield part, cut


def windows(ids, cut, width):
    # Keep as much left context as possible and count each answer position once.
    while cut < len(ids):
        end = min(len(ids), cut+width//2)
        if cut <= width:
            end = min(len(ids), width+1)
        start = max(0, end-width-1)
        yield ids[start:end], cut-start
        cut = end


def summarize(rows):
    changes = [r['change'] for r in rows]
    count = sum(r['tokens'] for r in rows)
    if not count or not all(math.isfinite(x) for x in changes):
        raise ValueError('Invalid evaluation')
    return dict(turns=len(rows), answer_tokens=count, improved=sum(x < 0 for x in changes),
                median=statistics.median(changes), mean=statistics.mean(changes),
                per_token=sum(r['change']*r['tokens'] for r in rows)/count)


def score(model, samples):
    import torch
    from torch.nn.functional import cross_entropy

    totals = []
    with torch.inference_mode():
        for ids, cut in samples:
            total = 0.
            for part, first in windows(ids, cut, model.cfg.context):
                x = torch.tensor([part])
                logits = model(x[:, :-1])[0, first-1:]
                total += cross_entropy(logits, x[0, first:], reduction='sum').item()
            totals.append(total/(len(ids)-cut))
    return totals


def compare(parent, run, tokens, out, course=None):
    import numpy as np
    from safetensors.torch import load_file
    import torch
    from decoder import LanguageModel, Shape

    if out.exists():
        raise ValueError('Use a new report path')
    torch.set_num_threads(2)
    info = audit(parent, run)
    config = read(run/'config.json')
    samples, topics = {}, None
    if course is not None:
        from kitchen_validation import kitchen_samples
        samples, topics = kitchen_samples(course, tokens, config)
    for lang in ('en', 'ar'):
        name = f'dev-{lang}-chat.bin'
        if digest(tokens/name) != config['hashes'][name]:
            raise ValueError('Wrong development stream')
        if course is None:
            samples[lang] = list(turns(np.fromfile(tokens/name, dtype='<u2').tolist()))
    model = LanguageModel(Shape(**config['shape'])).eval()
    model.load_state_dict(load_file(str(parent/'best.safetensors')))
    before = {lang: score(model, rows) for lang, rows in samples.items()}
    selected = run/'best.safetensors'
    sha = digest(selected)
    model.load_state_dict(load_file(str(selected)))
    if not info['finalized']:
        saved = torch.load(run/'resume.pt', map_location='cpu', weights_only=True, mmap=True)
        if (saved['state']['step'] != info['selected_step'] or
                any(not torch.equal(x, saved['weights'][k]) for k, x in model.state_dict().items())):
            raise ValueError('Selected weights do not match the current resume step')
        del saved
    if digest(selected) != sha:
        raise ValueError('Checkpoint changed while loading')
    rows, totals = {}, {}
    for lang, cases in samples.items():
        after = score(model, cases)
        rows[lang] = [dict(index=i, tokens=len(ids)-cut, parent=a, selected=b, change=b-a)
                      for i, ((ids, cut), a, b) in enumerate(zip(cases, before[lang], after, strict=True))]
        totals[lang] = summarize(rows[lang])
    extra = {}
    if course is not None:
        from kitchen_validation import breakdown
        extra = dict(kitchen=breakdown(rows, topics), course=digest(course/'manifest.json'),
                     evaluator=digest(Path(__file__).with_name('kitchen_validation.py')))
        print(extra['kitchen']['paired'])
    write(out, dict(**extra, parent=info['parent'], step=info['selected_step'], configuration=info['configuration'],
                    checkpoint=sha, implementation=digest(Path(__file__)), totals=totals, details=rows))
    print(totals)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('parent', 'run', 'tokens', 'out'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--kitchen', type=Path)
    args = parser.parse_args()
    compare(args.parent, args.run, args.tokens, args.out, args.kitchen)
