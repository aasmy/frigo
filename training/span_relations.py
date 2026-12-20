"""Compare candidate phrases across the visible turns of a conversation."""
from collections import defaultdict
import re
from unicodedata import normalize

from answer_spans import options
from posttrain import ROLE

SOURCES = ('context', 'earlier', 'update', 'question')
COLUMNS = (
    'one', 'two', 'three', 'four', 'starts', 'ends', 'number', 'digits',
    'before_number', 'after_number', 'left_in_question', 'right_in_question',
    'left_context_in_question', 'right_context_in_question', 'shared_context',
    *(prefix+'_'+source for prefix in ('from', 'occurs', 'whole') for source in SOURCES),
)


def canonical(text):
    return re.sub(r'[\u0640\u064b-\u065f\u0670]', '', normalize('NFC', text).casefold())


def sources(ids, words):
    """Assign word offsets to speakers. Ignore acknowledgements entirely."""
    mapping = {}
    pos, turn = 0, 0
    while pos < len(ids)-1:
        if ids[pos] != (2 if turn == 0 else 3 if turn % 2 else 4):
            raise ValueError('Unexpected role')
        end = ids.index(1, pos+1)
        for idx in range(pos+1, end):
            if ids[idx] < 5:
                raise ValueError('Reserved token')
            if not turn or turn % 2:
                mapping[idx] = turn
        pos = end+1
        turn += 1
    if pos != len(ids)-1 or ids[pos] != ROLE['assistant'] or turn < 2 or turn % 2:
        raise ValueError('Incomplete prompt')
    result = []
    for _, start, end, _ in words:
        current = mapping.get(start)
        if current is None or start > end or current != mapping.get(end):
            raise ValueError('Unexpected word offsets')
        result.append((current, 'context' if not current else 'question' if current == turn-1
                       else 'update' if current == turn-3 else 'earlier'))
    return result


def relations(ids, words, spans):
    """One vector per candidate, in exactly the order of the span scores."""
    if not spans or spans != list(options(words)):
        raise ValueError('Misaligned candidates')
    turns, origin = zip(*sources(ids, words))
    segments = [w[3] for w in words]
    phrases = [canonical(text) for _, _, text in spans]
    occurrences, complete = defaultdict(set), defaultdict(set)
    endings, beginnings = defaultdict(set), defaultdict(set)
    bounds = []
    for (a, b, _), text in zip(spans, phrases, strict=True):
        if not text or turns[a] != turns[b]:
            raise ValueError('Invalid phrase')
        first = a == 0 or segments[a-1] != segments[a]
        last = b+1 == len(words) or segments[b] != segments[b+1]
        bounds.append((first, last))
        occurrences[origin[a]].add(text)
        if first and last:
            complete[origin[a]].add(text)
        beginnings[a].add(text)
        endings[b].add(text)
    question = occurrences['question']
    shared = question & complete['context']
    matched = bool(shared & occurrences['update'])
    rows = []
    for (a, b, _), text, (first, last) in zip(spans, phrases, bounds, strict=True):
        left = endings[a-1] if a and turns[a-1] == turns[a] else set()
        right = beginnings[b+1] if b+1 < len(words) and turns[b+1] == turns[b] else set()
        values = (
            *(b-a == n for n in range(4)), first, last,
            bool(re.fullmatch(r'\d+(?:[.,٫/]\d+)*', text)), any(c.isdigit() for c in text),
            any(p[0].isdigit() for p in right), any(p[-1].isdigit() for p in left),
            bool(left & question), bool(right & question),
            bool(left & shared), bool(right & shared), matched,
            *(origin[a] == s for s in SOURCES),
            *(text in occurrences[s] for s in SOURCES),
            *(text in complete[s] for s in SOURCES),
        )
        rows.append(values)
    return rows
