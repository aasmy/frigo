"""Train matched answer-span heads with and without frozen decoder context."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path
import random

import torch
from torch import nn
from safetensors.torch import load_file, save_file

from answer_spans import inventory, load
from decoder import LanguageModel, Shape
from experiment import digest, read, write
from focused_fit import Guard
from posttrain import verify_base
from pretrain import now

SEED = 417
FILES = ('span_fit.py', 'answer_spans.py', 'decoder.py', 'posttrain.py', 'paired_loss.py',
         'dialogues.py', 'focused_fit.py')


@torch.no_grad()
def extract(model, rows):
    """Pool the same word offsets from input vectors and final causal states."""
    if model.training or not rows:
        raise ValueError('Expected nonempty evaluation inputs')
    ids = nn.utils.rnn.pad_sequence([torch.tensor(r['ids']) for r in rows], batch_first=True)
    embeddings = model.tokens(ids)
    x = embeddings+model.pos(torch.arange(ids.size(1)))
    for layer in model.layers:
        x = layer(x)
    states = model.norm(x)
    # Avoid mixing byte fragments of the same word or selecting half a number.
    pooled = []
    for i, row in enumerate(rows):
        def collect(source):
            return torch.stack([source[i, a:b+1].mean(0) for _, a, b, _ in row['words']])
        result = torch.stack([collect(embeddings), collect(states)]).half()
        if not torch.isfinite(result).all():
            raise ValueError('Invalid word features')
        pooled.append(result)
    return pooled


def gather(rows, features, indices, kind):
    batch = [rows[i] for i in indices]
    vectors = nn.utils.rnn.pad_sequence([features[i][kind] for i in indices], batch_first=True).float()
    width = max(len(r['options']) for r in batch)
    edges = torch.zeros(len(batch), vectors.size(1), dtype=torch.long)
    spans = torch.zeros(len(batch), width, 2, dtype=torch.long)
    valid = torch.zeros(len(batch), width, dtype=torch.bool)
    targets = torch.zeros_like(valid)
    for i, r in enumerate(batch):
        groups = [w[-1] for w in r['words']]
        if not r['options'] or len(groups) != len(features[indices[i]][kind]):
            raise ValueError('Missing spans or misaligned features')
        edges[i, :len(groups)] = torch.tensor([
            1+int(j == 0 or groups[j-1] != g)+2*int(j+1 == len(groups) or groups[j+1] != g)
            for j, g in enumerate(groups)])
        n = len(r['options'])
        spans[i, :n] = torch.tensor([(a, b) for a, b, _ in r['options']])
        valid[i, :n] = True
        targets[i, r['matches']] = True
    return (vectors, edges, spans, valid), targets


class SpanHead(nn.Module):
    def __init__(self, size=768, width=96):
        super().__init__()
        self.project = nn.Sequential(nn.LayerNorm(size), nn.Linear(size, width))
        self.position = nn.Embedding(512, width)
        self.edge = nn.Embedding(5, width, padding_idx=0)
        self.blocks = nn.ModuleList(nn.TransformerEncoderLayer(
            width, 4, width*3, dropout=0.1, activation='gelu', batch_first=True,
            norm_first=True) for _ in range(2))
        self.ends = nn.Sequential(nn.LayerNorm(width), nn.Linear(width, width))
        self.score = nn.Sequential(nn.Linear(2*width, width), nn.GELU(), nn.Linear(width, 1))

    def forward(self, vectors, edges, spans, valid):
        x = self.project(vectors)+0.2*(self.edge(edges)+self.position(torch.arange(edges.size(1))))
        for block in self.blocks:
            x = block(x, src_key_padding_mask=edges.eq(0))
        x = self.ends(x)
        ends = x[torch.arange(len(x))[:, None, None], spans]
        scores = self.score(ends.flatten(2)).squeeze(-1)
        if not torch.isfinite(scores).all():
            raise ValueError('Invalid scores')
        return scores.masked_fill(~valid, -torch.inf)


def marginal(scores, targets):
    if (scores.shape != targets.shape or not targets.any(1).all()
            or not torch.isfinite(scores[targets]).all()):
        raise ValueError('Missing or masked target')
    right = scores.masked_fill(~targets, -torch.inf)
    return (scores.logsumexp(1)-right.logsumexp(1)).mean()


@torch.inference_mode()
def predict(head, rows, features, indices, kind):
    head.eval()
    answers = []
    for start in range(0, len(indices), 32):
        group = indices[start:start+32]
        inputs, _ = gather(rows, features, group, kind)
        chosen = head(*inputs).argmax(1).tolist()
        for i, index in zip(group, chosen, strict=True):
            answers.append(rows[i]['options'][index][2])
    return answers


def assess(rows, indices, answers, seen):
    counts = defaultdict(Counter)
    for i, answer in zip(indices, answers, strict=True):
        row = rows[i]
        for key in ('all', row['group'], 'seen' if row['answer'] in seen else 'new'):
            counts[key]['rows'] += 1
            counts[key]['exact'] += answer == row['answer']
    for i in range(0, len(indices), 2):
        a, b = rows[indices[i]], rows[indices[i+1]]
        if (a['side'], b['side']) != (0, 1) or (a['group'], a['record']) != (b['group'], b['record']):
            raise ValueError('Broken pair')
        for key in ('all', a['group']):
            counts[key]['pairs'] += 1
            counts[key]['both'] += answers[i:i+2] == [a['answer'], b['answer']]
            counts[key]['identical'] += answers[i] == answers[i+1]
    return dict(counts)


def train(kind, data, features, train_ids, dev_ids, cfg, guard, folder):
    torch.manual_seed(cfg['seed'])
    head = SpanHead()
    opt = torch.optim.AdamW(head.parameters(), lr=cfg['lr'], weight_decay=0.01)
    rng = random.Random(cfg['seed'])
    order = train_ids.copy()
    seen = {data[i]['answer'] for i in train_ids}
    history = []
    for epoch in range(cfg['passes']):
        rng.shuffle(order)
        head.train()
        total = 0.
        for start in range(0, len(order), cfg['batch']):
            guard.wait()
            group = order[start:start+cfg['batch']]
            inputs, labels = gather(data, features, group, kind)
            opt.zero_grad(set_to_none=True)
            loss = marginal(head(*inputs), labels)
            loss.backward()
            torch.nn.utils.clip_grad_norm_(head.parameters(), 1., error_if_nonfinite=True)
            opt.step()
            total += loss.item()*len(group)
        answers = predict(head, data, features, dev_ids, kind)
        scores = assess(data, dev_ids, answers, seen)
        history.append(dict(epoch=epoch+1, loss=total/len(order), scores=scores))
        print(kind, epoch+1, scores['all'], flush=True)
    prefix = ('tokens', 'context')[kind]
    weights = folder/(prefix+'.safetensors')
    outputs = folder/(prefix+'.json')
    save_file(head.state_dict(), str(weights))
    write(outputs, answers)
    return dict(kind=prefix, history=history, weights=digest(weights), outputs=digest(outputs))


def stored_features(folder, data, build, guard, chunk=60):
    # Each completed shard is bound to this run. Incomplete writes can be
    # regenerated without re-encoding the other conversations.
    signature = digest(folder/'settings.json')
    for start in range(0, len(data), chunk):
        guard.wait()
        rows = data[start:start+chunk]
        path = folder/f'words-{start}.safetensors'
        marker = path.with_suffix('.json')
        if marker.exists():
            if read(marker) != dict(settings=signature, features=digest(path)):
                raise ValueError('Changed feature cache')
        else:
            tensors = {}
            for i in range(0, len(rows), 6):
                guard.wait()
                for j, vector in enumerate(build(rows[i:i+6])):
                    tensors[str(i+j)] = vector
            temp = path.with_suffix('.pending')
            save_file(tensors, str(temp))
            temp.replace(path)
            write(temp, dict(settings=signature, features=digest(path)))
            temp.replace(marker)
            print(now(), 'encoded', start+len(rows), flush=True)
    features = []
    for start in range(0, len(data), chunk):
        values = load_file(str(folder/f'words-{start}.safetensors'))
        for i, row in enumerate(data[start:start+chunk]):
            vector = values[str(i)]
            if vector.shape != (2, len(row['words']), 768) or not torch.isfinite(vector).all():
                raise ValueError('Invalid cached features')
            features.append(vector)
    return features


def run(args):
    torch.set_num_threads(1)
    folder = args.output
    guard = Guard(folder)
    guard.wait()
    if (folder.exists() != args.resume or (folder/'report.json').exists()
            or digest(args.audit) != args.signature):
        raise ValueError('Unexpected output state or audit mismatch')
    audit = read(args.audit)
    base = verify_base(args, read(args.course/'manifest.json'))
    code = {k: digest(Path(__file__).with_name(k)) for k in FILES}
    if (code['decoder.py'] != digest(args.own/'decoder.py')
            or audit['course'] != digest(args.course/'manifest.json')
            or base['tokenizer.json'] != audit['vocab']
            or any(code.get(k) != v for k, v in audit['code'].items())):
        raise ValueError('Changed source or training materials')
    data = load(args.course, args.own/'tokenizer.json')
    check = inventory(data)
    if any(check[k] != audit[k] for k in check) or check['counts']['all']['missing']:
        raise ValueError('Failed to reproduce audit')
    train_ids = [i for i, r in enumerate(data) if r['record'] not in audit['held']]
    dev_ids = [i for i, r in enumerate(data) if r['record'] in audit['held']]
    cfg = dict(seed=SEED, passes=12, lr=0.001, batch=32, held=audit['held'], code=code,
               base=base, audit=args.signature, version=str(torch.__version__), started=now(),
               train=len(train_ids), dev=len(dev_ids), parameters=sum(p.numel() for p in SpanHead().parameters()))
    if args.resume:
        old = read(folder/'settings.json')
        if old != dict(cfg, started=old['started']):
            raise ValueError('Resume settings changed')
    else:
        folder.mkdir(parents=True, exist_ok=False)
        write(folder/'settings.json', cfg)
    with torch.device('meta'):
        model = LanguageModel(Shape()).eval().requires_grad_(False)
    model.load_state_dict(load_file(str(args.own/'best.safetensors')), assign=True)
    features = stored_features(folder, data, lambda rows: extract(model, rows), guard)
    del model
    trials = [train(k, data, features, train_ids, dev_ids, cfg, guard, folder) for k in range(2)]
    write(folder/'report.json', dict(settings=digest(folder/'settings.json'), trials=trials,
                                    finished=now()))
    print(digest(folder/'report.json'))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'own', 'audit', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--signature', required=True)
    parser.add_argument('--resume', action='store_true')
    run(parser.parse_args())
