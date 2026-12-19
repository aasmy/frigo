"""Report visible loops separately from truncation and conversation echoes."""
import argparse
from collections import Counter
from pathlib import Path
import re

from boundaries import normalize
from experiment import digest, read, write


def words(text):
    return re.findall(r'\w+', normalize(text))


def loop(tokens):
    """Require at least three adjacent copies covering six or more tokens."""
    for width in range(1, min(16, len(tokens)//3)+1):
        matched = 0
        for i in range(width, len(tokens)):
            matched = matched + 1 if tokens[i] == tokens[i-width] else 0
            if matched + width >= max(6, 3*width):
                return True
    return False


def inspect(row, reply):
    if (row['lang'], row['topic']) != (reply['lang'], reply['topic']):
        raise ValueError('Different reply order')
    flags = []
    text = words(reply['reply'])
    if not reply['ended']:
        flags.append('incomplete')
    if not text:
        return flags + ['empty']
    if loop(text):
        flags.append('loop')
    if text == words(row['messages'][-1]['content']):
        flags.append('prompt_echo')
    if any(text == words(m['content']) for m in row['messages'] if m['role'] == 'assistant'):
        flags.append('earlier_reply')
    return flags


def summarize(rows, replies):
    checks = [inspect(r, a) for r, a in zip(rows, replies, strict=True)]
    return dict(rows=len(rows), flagged=sum(bool(c) for c in checks),
                counts=dict(Counter(f for c in checks for f in c)),
                cases=[dict(index=i, lang=rows[i]['lang'], flags=c) for i, c in enumerate(checks) if c])


def audit(course, folder):
    previous = read(folder/'review.json')
    if (previous['course'] != digest(course/'manifest.json')
            or previous['replies'] != digest(folder/'replies.json')):
        raise ValueError('Different baseline')
    data = {}
    for split, info in read(course/'manifest.json')['splits'].items():
        if digest(course/(split+'.json')) != info['sha256']:
            raise ValueError('Different course')
        data[split] = read(course/(split+'.json'))
    rows = [r for r in data['test'] if r['topic'] == 'recall']
    cases = [r for split in ('train', 'validation', 'test') for r in data[split]]
    references = [dict(lang=r['lang'], topic=r['topic'], reply=r['answer'], ended=True) for r in cases]
    return dict(review=digest(folder/'review.json'), implementation=digest(Path(__file__)),
                baseline=summarize(rows, read(folder/'replies.json')),
                references=summarize(cases, references))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'folder', 'output'):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    if args.output.exists():
        parser.error('Use a new report path')
    result = audit(args.course, args.folder)
    write(args.output, result)
    print(result['baseline'], result['references']['counts'])
