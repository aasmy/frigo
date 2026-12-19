"""Training-only contrasts at the first token where an answer must change."""
import argparse
from collections import Counter
from pathlib import Path

import torch
from torch.nn import functional as F
from tokenizers import Tokenizer

from experiment import digest, read, write
from instruction_check import NOTEBOOK_COURSE
from notebook_audit import reviewed
from notebook_course import check
from posttrain import encode_turn


def branch(left, right):
    if any(len(ids) < 2 or ids[-1] != 1 or min(ids[:-1]) < 5 for ids in (left, right)):
        raise ValueError('Expected two complete targets')
    for i, (a, b) in enumerate(zip(left, right)):
        if a != b:
            return i, a, b
    raise ValueError('No distinct token')


def pairs(course, vocabulary):
    manifest = course/'manifest.json'
    info = read(manifest)
    path = course/'train.json'
    if (digest(manifest) != NOTEBOOK_COURSE or digest(path) != info['splits']['train']['sha256']
            or digest(vocabulary) != info['vocabulary']):
        raise ValueError('Unexpected training course or vocabulary')
    rows = [r for r in read(path) if r.get('source') == 'notebook']
    if not reviewed(rows):
        raise ValueError('Unreviewed rows')
    check(rows)
    tok = Tokenizer.from_file(str(vocabulary))
    for left, right in zip(rows[::2], rows[1::2], strict=True):
        fields = ('lang', 'topic', 'record', 'variation')
        if (any(left[k] != right[k] for k in fields) or [left['side'], right['side']] != [0, 1]):
            raise ValueError('Mismatched pair')
        sequences = [encode_turn(tok, r, True) for r in (left, right)]
        starts = [y.count(-100) for _, y in sequences]
        i, a, b = branch(*(labels[start:] for (_, labels), start in zip(sequences, starts)))
        # Only prompt and common answer tokens may precede the prediction.
        prefixes = [ids[:start+i] for (ids, _), start in zip(sequences, starts)]
        if prefixes[0] == prefixes[1]:
            raise ValueError('Indistinguishable evidence')
        yield dict(group=left['lang']+'-'+left['topic'], record=left['record'],
                   shared=i, inputs=prefixes, tokens=[a, b])


def contrast(logits, tokens):
    """Mean binary loss within each pair, on top of ordinary full-vocabulary loss."""
    if (logits.ndim != 3 or logits.shape[1] != 2 or not len(logits)
            or tokens.shape != logits.shape[:2] or tokens.dtype != torch.long
            or (tokens[:, 0] == tokens[:, 1]).any() or (tokens < 0).any()
            or (tokens >= logits.shape[-1]).any() or not torch.isfinite(logits).all()):
        raise ValueError('Invalid paired scores or targets')
    indices = torch.stack((tokens, tokens.flip(1)), dim=-1)
    scores = logits.float().gather(2, indices)
    return F.softplus(scores[:, :, 1]-scores[:, :, 0]).mean()


def inventory(course, vocabulary, out):
    if out.exists():
        raise ValueError('Use a new report path')
    records = list(pairs(course, vocabulary))
    counts = Counter(x['group'] for x in records)
    shared = Counter(x['group'] for x in records if x['shared'])
    stop = Counter(x['group'] for x in records if 1 in x['tokens'])
    report = dict(total=len(records), counts=dict(counts), shared=dict(shared), stop=dict(stop),
                  longest=max(len(p) for r in records for p in r['inputs']),
                  vocabulary=digest(vocabulary), manifest=NOTEBOOK_COURSE, code=digest(Path(__file__)))
    write(out, report)
    print(report)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'vocabulary', 'out'):
        parser.add_argument(name, type=Path)
    inventory(**vars(parser.parse_args()))
