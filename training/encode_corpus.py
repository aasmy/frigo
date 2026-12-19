"""Train a bilingual byte vocabulary and stream private data into token shards."""
import argparse
from contextlib import ExitStack
from collections import Counter
import json
from pathlib import Path
import random

import numpy as np
from tokenizers import Tokenizer, decoders, models, pre_tokenizers, trainers

from experiment import digest, write

SPECIAL = ['<pad>', '<end>', '<system>', '<user>', '<assistant>']
VOCAB = 24576


def records(folder, name):
    with (folder / name).open(encoding='utf8') as f:
        for line in f:
            yield json.loads(line)


def sample(folder, per_language=9000):
    # Reservoir sampling avoids fitting on just the first source file.
    rng = random.Random(47)
    pools = {'ar': [], 'en': []}
    seen = Counter()
    for r in records(folder, 'language.jsonl'):
        if r['split'] != 'train':
            continue
        lang = r['lang']
        pool = pools[lang]
        seen[lang] += 1
        if len(pool) < per_language:
            pool.append(r['text'][:1500])
        else:
            index = rng.randrange(seen[lang])
            if index < per_language:
                pool[index] = r['text'][:1500]
    for lang in pools:
        yield from pools[lang]
    for r in records(folder, 'dialogues.jsonl'):
        if r['split'] == 'train':
            yield r['q']
            yield r['a']


def fit(texts, size=VOCAB):
    tok = Tokenizer(models.BPE())
    tok.pre_tokenizer = pre_tokenizers.ByteLevel(add_prefix_space=False)
    tok.decoder = decoders.ByteLevel()
    trainer = trainers.BpeTrainer(vocab_size=size, min_frequency=3, special_tokens=SPECIAL,
                                  initial_alphabet=pre_tokenizers.ByteLevel.alphabet(), show_progress=False)
    tok.train_from_iterator(texts, trainer)
    if tok.get_vocab_size() > 65535 or any(tok.token_to_id(t) != i for i, t in enumerate(SPECIAL)):
        raise ValueError('Unsupported vocabulary')
    return tok


def stream(folder, out, tok):
    with ExitStack() as stack:
        handles, counts = {}, Counter()

        def append(name, ids):
            if name not in handles:
                handles[name] = stack.enter_context((out / (name + '.bin')).open('wb'))
            handles[name].write(np.asarray(ids, dtype='<u2').tobytes())
            counts[name] += len(ids)

        def flush(rows):
            encodings = tok.encode_batch([r['text'] for r in rows])
            buffers = {}
            for row, enc in zip(rows, encodings, strict=True):
                label = 'food' if row['food'] else 'general'
                name = row['split'] + '-' + row['lang'] + '-' + label
                buffers.setdefault(name, []).extend(enc.ids + [1])
            for name, ids in buffers.items():
                append(name, ids)

        batch = []
        for n, row in enumerate(records(folder, 'language.jsonl'), 1):
            if row['split'] not in ('dev', 'train'):
                continue
            batch.append(row)
            if len(batch) == 512:
                flush(batch)
                batch = []
            if n % 50000 == 0:
                print(n, 'documents', sum(counts.values()), 'tokens', flush=True)
        if batch:
            flush(batch)
        for row in records(folder, 'dialogues.jsonl'):
            if row['split'] not in ('dev', 'train'):
                continue
            q, a = tok.encode_batch([row['q'], row['a']])
            append(row['split'] + '-' + row['lang'] + '-chat', [3, *q.ids, 1, 4, *a.ids, 1])
    return dict(counts)


def main(folder, out):
    original = json.loads((folder / 'hashes.json').read_text())
    for name in ('language.jsonl', 'dialogues.jsonl', 'sources.json', 'counts.json'):
        if digest(folder / name) != original.get(name):
            raise ValueError('Input digest mismatch')
    out.mkdir(exist_ok=False, parents=True)
    write(out / 'input.json', original)
    tok = fit(sample(folder))
    tok.save(str(out / 'tokenizer.json'))
    print('Vocabulary', tok.get_vocab_size(), flush=True)
    counts = stream(folder, out, tok)
    print(counts)
    write(out / 'counts.json', counts)
    write(out / 'hashes.json', {p.name: digest(p) for p in out.iterdir() if p.is_file()})


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('input', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    main(args.input, args.output)
