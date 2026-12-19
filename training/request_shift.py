"""Frozen language and topic shift checks. No fitting or threshold changes."""
import argparse
from collections import Counter
from pathlib import Path

import numpy as np

from experiment import digest, read, write
from paired_requests import key, PARTITIONS
from request_baseline import decisions, LANGS, report, scores
from review import check_files

HERE = Path(__file__).with_name('request_checks.txt')
GROUPS = {'recipe', 'order', 'appliance', 'nutrition', 'shopping', 'other'}


def prompts(excluded):
    seen = set(excluded)
    for number, line in enumerate(HERE.read_text('utf-8-sig').splitlines(), 1):
        if not line or line.startswith('#'):
            continue
        group, en, ar = line.split('|')
        if group not in GROUPS or not en.strip() or not ar.strip():
            raise ValueError('Invalid prompt pair')
        for prompt in (en, ar):
            if key(prompt) in seen:
                raise ValueError(f'Prompt overlap on line {number}')
            seen.add(key(prompt))
        yield dict(id=str(number), en=en, ar=ar,
                   intent='cooking_recipe' if group == 'recipe' else group)


def probe(outputs):
    expected = [r for r in outputs if r['intent'] in ('cooking_recipe', 'order', 'appliance')]
    unexpected = [r for r in outputs if r['intent'] not in ('cooking_recipe', 'order', 'appliance')]
    summary = dict(known=report(expected), all=report(outputs),
                   new_topics=dict(Counter(r['intent'] for r in unexpected)))
    summary['new_topic_false_positives'] = {
        lang: dict(Counter(r['intent'] for r in unexpected if r[lang])) for lang in LANGS}
    return summary


def run(source, model, out):
    check_files(model)
    original = read(model/'result.json')
    if original['source'] != digest(source/'manifest.json'):
        raise ValueError('Different prompt source')
    files = read(source/'manifest.json')['files']
    excluded = set()
    for split in PARTITIONS:
        name = split+'.json'
        if digest(source/name) != files[name]:
            raise ValueError('Changed requests')
        excluded.update(key(r[lang]) for r in read(source/name) for lang in LANGS)
    rows = list(prompts(excluded))
    params = read(model/'coefficients.json')
    weights = np.array(params['weights'])
    results = decisions(rows, scores(rows, params['vocab'], weights), params['threshold'])
    summary = probe(results)
    out.mkdir(exist_ok=False, parents=True)
    write(out/'decisions.json', results)
    write(out/'report.json', dict(baseline=digest(model/'hashes.json'), prompts=digest(HERE),
                                  implementation=digest(Path(__file__)), metrics=summary))
    print(summary)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('source', 'model', 'out'):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    run(args.source, args.model, args.out)
