"""Small independent phrase reader for controlled bilingual shopping tests."""
from collections import defaultdict
from zlib import crc32

import torch
from torch import nn

from answer_spans import boundaries, options
from span_relations import canonical, sources

BUCKETS = 4096
ROLES = ('opening', 'earlier', 'update', 'question')
FLAGS = (
    'one', 'two', 'three', 'four', 'first', 'last', 'number', 'digits',
    'longer_match', 'near_number', 'item_left', 'item_right', 'question_overlap',
    *(prefix+'_'+role for prefix in ('from', 'in', 'whole') for role in ROLES),
)


def describe(ids, words, spans):
    """Compare contiguous phrases in the opening, updates and question."""
    turns, roles = zip(*sources(ids, words))
    roles = ['opening' if t == turns[0] and r not in ('question', 'update') else r
             for t, r in zip(turns, roles)]
    groups = [w[3] for w in words]
    phrases = [canonical(text) for _, _, text in spans]
    complete = defaultdict(set)
    seen = defaultdict(set)
    edges = []
    for (a, b, _), text in zip(spans, phrases):
        first = a == 0 or groups[a] != groups[a-1]
        last = b+1 == len(words) or groups[b] != groups[b+1]
        edges.append((first, last))
        seen[roles[a]].add(text)
        if first and last:
            complete[roles[a]].add(text)

    common = seen['opening'] & seen['question']
    mentioned = bool(common & seen['update'])
    matched = set()
    partial = set()
    for (a, b, _), text in zip(spans, phrases):
        if roles[a] == 'update' and text in common:
            matched.update(range(a, b+1))
        if (a != b and text in seen['opening'] and text in seen['update']):
            partial.update((i, j) for i in range(a, b+1) for j in range(i, b+1) if (i, j) != (a, b))
    flags = []
    for (a, b, _), text, (start, end) in zip(spans, phrases, edges):
        left = [i for i in range(max(0, a-4), a) if turns[i] == turns[a]]
        right = [i for i in range(b+1, min(b+5, len(words))) if turns[i] == turns[b]]
        flags.append((
            *(b-a == n for n in range(4)), start, end, text.isdecimal(),
            any(c.isdigit() for c in text), (a, b) in partial,
            any(words[i][0].isdecimal() for i in left+right),
            not matched.isdisjoint(left), not matched.isdisjoint(right), mentioned,
            *(roles[a] == r for r in ROLES),
            *(text in seen[r] for r in ROLES),
            *(text in complete[r] for r in ROLES),
        ))
    return torch.tensor(flags, dtype=torch.bool)


def inputs(messages, tokenizer):
    ids, words = boundaries(messages, tokenizer)
    spans = list(options(words))
    flags = describe(ids, words, spans)
    singles = [i for i, (a, b, _) in enumerate(spans) if a == b]
    keys = [2+crc32(canonical(w[0]).encode()) % BUCKETS for w in words]
    tensors = (torch.tensor(keys), flags[singles],
               torch.tensor([(a, b) for a, b, _ in spans]), flags)
    return tensors, [text for _, _, text in spans]


def batches(data, indices, size):
    for start in range(0, len(indices), size):
        group = indices[start:start+size]
        items = [data[i] for i in group]
        tensors = tuple(nn.utils.rnn.pad_sequence(values, batch_first=True)
                        for values in zip(*(item[0] for item in items), strict=True))
        yield group, tensors


class Reader(nn.Module):
    def __init__(self, width=48):
        super().__init__()
        self.words = nn.Embedding(BUCKETS+2, width, padding_idx=0)
        self.positions = nn.Embedding(512, width)
        self.indicators = nn.Linear(len(FLAGS), width)
        self.blocks = nn.ModuleList(nn.TransformerEncoderLayer(
            width, 4, width*2, dropout=0.1, batch_first=True, norm_first=True,
            activation='gelu') for _ in range(2))
        self.ends = nn.LayerNorm(width)
        self.score = nn.Sequential(nn.Linear(2*width+len(FLAGS), width), nn.GELU(),
                                   nn.Linear(width, 1))

    def forward(self, keys, flags, spans, links):
        mask = keys.eq(0)
        if self.training:
            keys = keys.masked_fill((torch.rand(keys.shape) < 0.25) & ~mask, 1)
        x = (self.words(keys)*0.35 + self.indicators(flags.float())
             + self.positions(torch.arange(keys.size(1)))*0.1)
        for block in self.blocks:
            x = block(x, src_key_padding_mask=mask)
        ends = self.ends(x)[torch.arange(len(x))[:, None, None], spans].flatten(2)
        scores = self.score(torch.cat((ends, links.float()), dim=2)).squeeze(-1)
        if not torch.isfinite(scores).all():
            raise ValueError('Invalid reader scores')
        return scores.masked_fill(~links.any(-1), -torch.inf)


@torch.inference_mode()
def predict(reader, data):
    reader.eval()
    outputs = []
    for group, tensors in batches(data, list(range(len(data))), 64):
        choices = reader(*tensors).argmax(1).tolist()
        outputs.extend(data[i][1][j] for i, j in zip(group, choices, strict=True))
    return outputs
