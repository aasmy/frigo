"""Fit a phrase matching residual against a pinned contextual reader control."""
import argparse
import hashlib
from pathlib import Path
import random

import torch
from torch import nn
from safetensors.torch import save_file

from answer_spans import inventory, load
from experiment import digest, read, write
from focused_fit import Guard
from pretrain import now
from span_fit import SpanHead, assess, gather, marginal, stored_features
from span_relations import COLUMNS, relations
from span_review import restore

FILES = ('span_relations.py', 'linked_fit.py', 'span_review.py')


def link_inputs(rows):
    return [torch.tensor(relations(r['ids'], r['words'], r['options']), dtype=torch.bool)
            for r in rows]


class LinkedHead(SpanHead):
    def __init__(self, size=768, width=96):
        super().__init__(size, width)
        self.links = nn.Sequential(nn.Linear(len(COLUMNS), width), nn.GELU(),
                                   nn.Linear(width, width), nn.GELU(), nn.Linear(width, 1))

    def forward(self, vectors, edges, spans, valid, links):
        if links.shape != (*valid.shape, len(COLUMNS)):
            raise ValueError('Unexpected link dimensions')
        scores = super().forward(vectors, edges, spans, valid)
        extra = self.links(links.float()).squeeze(-1)
        if not torch.isfinite(extra).all():
            raise ValueError('Invalid relationship score')
        return scores+extra


def batch(rows, features, links, indices):
    inputs, labels = gather(rows, features, indices, 1)
    flag = nn.utils.rnn.pad_sequence([links[i] for i in indices], batch_first=True)
    return (*inputs, flag), labels


@torch.inference_mode()
def predict(head, rows, features, links, indices):
    head.eval()
    answers = []
    for start in range(0, len(indices), 32):
        group = indices[start:start+32]
        inputs, _ = batch(rows, features, links, group)
        chosen = head(*inputs).argmax(1).tolist()
        answers.extend(rows[i]['options'][j][2] for i, j in zip(group, chosen, strict=True))
    return answers


def metrics(data, ids, answers, seen):
    stats = assess(data, ids, answers, seen)
    for i, answer in zip(ids, answers, strict=True):
        row = data[i]
        if row['group'].endswith('-recorded'):
            for key in ('all', row['group']):
                if row['side']:
                    stats[key]['missing'] += 1
                    stats[key]['missing_correct'] += answer == row['answer']
                    stats[key]['digits_when_missing'] += any(c.isdigit() for c in answer)
                else:
                    stats[key]['visible_correct'] += answer == row['answer']
    return stats


def frozen(folder, data, guard, signature):
    markers = [folder/f'words-{i}.json' for i in range(0, len(data), 60)]
    if hashlib.sha256(''.join(map(digest, markers)).encode()).hexdigest() != signature:
        raise ValueError('Unverified word shards')

    def refuse(_):
        raise ValueError('Missing frozen feature shard')

    return stored_features(folder, data, refuse, guard)


def code():
    return {name: digest(Path(__file__).with_name(name)) for name in FILES}


def run(args):
    torch.set_num_threads(1)
    guard = Guard(args.output)
    guard.wait()
    if args.output.exists():
        raise ValueError('Use a new directory')
    _, held = restore(args, digest(args.course/'manifest.json'))
    settings = read(args.run/'settings.json')
    data = load(args.course, args.own/'tokenizer.json')
    audit = read(args.audit)
    if any(audit[k] != v for k, v in inventory(data).items()) or held != audit['held']:
        raise ValueError('Different examples')
    features = frozen(args.run, data, guard, args.cache)
    links = link_inputs(data)
    order = [i for i, row in enumerate(data) if row['record'] not in held]
    dev = [i for i, row in enumerate(data) if row['record'] in held]
    seen = {data[i]['answer'] for i in order}
    control = args.run/'context.json'
    if digest(control) != read(args.run/'report.json')['trials'][1]['outputs']:
        raise ValueError('Changed reference predictions')
    baseline = metrics(data, dev, read(control), seen)
    torch.manual_seed(settings['seed'])
    rng = random.Random(settings['seed'])
    head = LinkedHead()
    opt = torch.optim.AdamW(head.parameters(), lr=settings['lr'], weight_decay=0.01)
    size = settings['batch']
    history = []
    args.output.mkdir()
    config = args.output/'settings.json'
    write(config, dict(code=code(), reference=args.report, cache=args.cache, columns=COLUMNS,
                       parameters=sum(p.numel() for p in head.parameters()), started=now(),
                       version=str(torch.__version__)))
    for epoch in range(settings['passes']):
        rng.shuffle(order)
        head.train()
        total = 0.
        for start in range(0, len(order), size):
            guard.wait()
            ids = order[start:start+size]
            inputs, labels = batch(data, features, links, ids)
            opt.zero_grad(set_to_none=True)
            loss = marginal(head(*inputs), labels)
            loss.backward()
            torch.nn.utils.clip_grad_norm_(head.parameters(), 1., error_if_nonfinite=True)
            opt.step()
            total += loss.item()*len(ids)
        answers = predict(head, data, features, links, dev)
        stats = metrics(data, dev, answers, seen)
        history.append(dict(epoch=epoch+1, loss=total/len(order), scores=stats))
        print(epoch+1, stats['all'], flush=True)
    weights, outputs = args.output/'linked.safetensors', args.output/'answers.json'
    save_file(head.state_dict(), str(weights))
    write(outputs, answers)
    report = args.output/'report.json'
    write(report, dict(settings=digest(config), weights=digest(weights), answers=digest(outputs),
                       history=history, baseline=baseline, finished=now()))
    print('baseline', baseline['all'], digest(report))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'own', 'audit', 'run', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--report', required=True)
    parser.add_argument('--cache', required=True)
    run(parser.parse_args())
