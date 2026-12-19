"""Describe the distribution of supervised answer openings without reading evaluation prompts."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path
from statistics import median

from tokenizers import Tokenizer

from experiment import digest, read, write


def profile(rows, encode):
    grouped = defaultdict(list)
    for row in rows:
        lang = row['lang']
        text = row['answer'].strip()
        ids = encode(text)
        if lang not in ('en', 'ar') or not ids or min(ids) < 5 or text != row['answer']:
            raise ValueError('Invalid target')
        for key in (lang, lang+'-'+row['topic']):
            grouped[key].append((ids[0], len(ids), text.isdecimal()))
    if not grouped:
        raise ValueError('No training targets')
    report = {}
    for key, group in grouped.items():
        starts = Counter(first for first, _, _ in group)
        counts = [n for _, n, _ in group]
        report[key] = dict(rows=len(group), tokens=sum(counts), median=median(counts),
            short=sum(n <= 5 for n in counts), short_tokens=sum(n for n in counts if n <= 5),
            digits=sum(digit for _, _, digit in group), starts=len(starts),
            most_common=starts.most_common(5))
    return report


def compare(vocab, courses):
    tok = Tokenizer.from_file(str(vocab))
    sha = digest(vocab)
    result = {}
    for path in courses:
        meta = read(path/'manifest.json')
        split = meta['splits']['train']
        source = path/'train.json'
        if (meta['vocabulary'] != sha or split['sha256'] != digest(source)
                or path.name in result):
            raise ValueError('Changed vocabulary, examples or duplicate name')
        rows = read(source)
        if len(rows) != split['total']:
            raise ValueError('Wrong row count')
        stats = profile(rows, lambda text: tok.encode(text).ids)
        result[path.name] = dict(manifest=digest(path/'manifest.json'), train=split['sha256'], groups=stats)
    return dict(vocab=sha, courses=result, code=digest(Path(__file__)))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('vocab', type=Path)
    parser.add_argument('out', type=Path)
    parser.add_argument('courses', type=Path, nargs='+')
    args = parser.parse_args()
    if args.out.exists():
        parser.error('Use an unused report path')
    report = compare(args.vocab, args.courses)
    write(args.out, report)
    for name, entry in report['courses'].items():
        for lang in ('en', 'ar'):
            print(name, lang, entry['groups'][lang])
