"""Measure extractive answer coverage before fitting on kitchen conversations."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path
import random
import re

from tokenizers import Tokenizer

from dialogues import SYSTEM
from experiment import digest, read, write
from paired_loss import pairs
from posttrain import own_prompt, ROLE

PART = r'[\w\u064b-\u065f\u0670]+'
WORD = re.compile(PART + r"(?:(?:['’-]|(?<=\d)[.,٫/](?=\d))" + PART + ')*')
SEED = 47
MAX_WORDS = 4


def boundaries(messages, tokenizer):
    """Map complete words back to the causal prompt without using an answer."""
    if not messages or messages[-1]['role'] != 'user':
        raise ValueError('Expected a final user turn')
    ids, words = [], []
    segment = 0
    for i, message in enumerate(messages):
        role, text = message['role'], message['content']
        if role != ('system' if i == 0 else 'user' if i % 2 else 'assistant'):
            raise ValueError('Unexpected conversation order')
        if not i and text != SYSTEM and not text.startswith(SYSTEM+'\n'):
            raise ValueError('Unexpected system instruction')
        encoded = tokenizer.encode(text)
        base = len(ids)+1
        ids.extend([ROLE[role], *encoded.ids, 1])
        if role == 'assistant':
            continue
        segment += 1
        previous = None
        for match in WORD.finditer(text, len(SYSTEM) if not i else 0):
            start, end = match.span()
            if previous is not None and text[previous:start] != ' ':
                segment += 1
            previous = end
            covered = [base+k for k, (a, b) in enumerate(encoded.offsets) if a < end and start < b]
            if not covered:
                raise ValueError('Word missing from token offsets')
            words.append((match[0], covered[0], covered[-1], segment))
    ids.append(4)
    if not words or ids != own_prompt(tokenizer, messages) or len(ids) > 512:
        raise ValueError('Invalid prompt representation')
    return ids, words


def options(words):
    for start, (_, _, _, segment) in enumerate(words):
        for end in range(start, min(len(words), start+MAX_WORDS)):
            if words[end][3] != segment:
                break
            yield start, end, ' '.join(w[0] for w in words[start:end+1])


def prepare(rows, tok):
    for row in rows:
        ids, words = boundaries(row['messages'], tok)
        spans = list(options(words))
        yield dict(ids=ids, words=words, options=spans,
                   matches=[i for i, s in enumerate(spans) if s[2] == row['answer']],
                   group=row['lang']+'-'+row['topic'], answer=row['answer'],
                   record=row['record'], side=row['side'])


def load(course, vocab):
    # This also checks the pinned course, vocabulary, record labels and both
    # sides of each contrast. The public validation and test files stay closed.
    if sum(1 for _ in pairs(course, vocab)) != 960:
        raise ValueError('Unexpected training set')
    rows = [r for r in read(course/'train.json') if r.get('source') == 'notebook']
    data = list(prepare(rows, Tokenizer.from_file(str(vocab))))
    if Counter(x['record'] for x in data) != {i: 48 for i in range(40)}:
        raise ValueError('Unexpected kitchens')
    return data


def inventory(data):
    held = sorted(random.Random(SEED).sample(range(40), 8))
    seen = {x['answer'] for x in data if x['record'] not in held}
    counts = defaultdict(Counter)
    for example in data:
        split = 'held' if example['record'] in held else 'train'
        for key in ('all', split, split+'-'+example['group']):
            stats = counts[key]
            stats['rows'] += 1
            stats['missing'] += not example['matches']
            stats['multiple'] += len(example['matches']) > 1
            stats['new_text'] += example['answer'] not in seen
            for k in ('ids', 'words', 'options'):
                stats['max_'+k] = max(stats['max_'+k], len(example[k]))
    return dict(held=held, counts=dict(counts))


def audit(course, vocab, output):
    if output.exists():
        raise ValueError('Use a new report')
    result = inventory(load(course, vocab))
    write(output, dict(**result, seed=SEED, max_words=MAX_WORDS, vocab=digest(vocab),
          course=digest(course/'manifest.json'), code={n: digest(Path(__file__).with_name(n))
          for n in ('answer_spans.py', 'posttrain.py', 'paired_loss.py', 'dialogues.py')}))
    for group in ('all', 'train', 'held'):
        print(group, result['counts'][group])
    print(digest(output))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'vocab', 'output'):
        parser.add_argument(name, type=Path)
    audit(**vars(parser.parse_args()))
