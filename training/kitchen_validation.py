"""Construct language-aligned validation turns from the fixed cooking course."""
from collections import Counter
from pathlib import Path

from dialogue_loss import summarize
from experiment import digest, read


def align(rows):
    groups = {lang: [r for r in rows if r['lang'] == lang and r.get('source') in ('recipe', 'history')]
              for lang in ('en', 'ar')}
    if not groups['en'] or len(groups['ar']) != len(groups['en']):
        raise ValueError('Incomplete kitchen pairs')
    def identity(row):
        return (row['source'], row['topic'], row.get('dish'), row.get('ref'), row.get('pair'),
                len(row['messages']))
    for a, b in zip(groups['en'], groups['ar'], strict=True):
        if identity(a) != identity(b) or not a['answer'] or not b['answer']:
            raise ValueError('Different scenario or topic')
    return groups


def kitchen_samples(course, tokens, config):
    from posttrain import encode_turn
    from tokenizers import Tokenizer

    meta = read(course/'manifest.json')
    if (digest(course/'validation.json') != meta['splits']['validation']['sha256']
            or meta['vocabulary'] != config['hashes']['tokenizer.json']
            or digest(tokens/'tokenizer.json') != meta['vocabulary']
            or digest(Path(__file__).with_name('posttrain.py')) != meta['files']['posttrain.py']):
        raise ValueError('Different kitchen evaluation inputs')
    tok = Tokenizer.from_file(str(tokens/'tokenizer.json'))
    groups = align(read(course/'validation.json'))
    samples = {}
    for lang, rows in groups.items():
        samples[lang] = []
        for row in rows:
            ids, mask = encode_turn(tok, row, True)
            samples[lang].append((ids, mask.count(-100)))
    return samples, [r['topic'] for r in groups['en']]


def breakdown(results, topics):
    pairs = Counter()
    for a, b, _ in zip(results['en'], results['ar'], topics, strict=True):
        left, right = a['change'] < 0, b['change'] < 0
        key = 'both' if left and right else 'english' if left else 'arabic' if right else 'neither'
        pairs[key] += 1
    detail = {}
    for lang, rows in results.items():
        detail[lang] = {topic: summarize([r for r, t in zip(rows, topics, strict=True) if t == topic])
                        for topic in sorted(set(topics))}
    return dict(paired=dict(pairs), by_topic=detail, topics=topics)
