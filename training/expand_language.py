"""Recover unused language articles with frozen tokenization and evaluation."""
import argparse
from collections import Counter
import json
from pathlib import Path
import shutil

from tokenizers import Tokenizer

from corpus import articles, fingerprint
from encode_corpus import records, stream
from experiment import digest, read, write


def checked(folder, name, hashes):
    path = folder/name
    if not path.resolve().is_relative_to(folder.resolve()) or digest(path) != hashes[name]:
        raise ValueError('Changed input '+name)
    return path


def novelty(row):
    # Prefixes also catch articles reprinted with slightly different endings.
    return fingerprint(row['text'][:240])


def dialogue_openings(previous):
    for row in records(previous, 'dialogues.jsonl'):
        for key in ('q', 'a'):
            yield fingerprint(row[key][:240])


def collect(data, previous, out):
    manifest = read(previous/'sources.json')
    if manifest != json.loads((data/'manifest.json').read_text('utf-8-sig')):
        raise ValueError('Mismatched archives')
    seen = {novelty(r) for r in records(previous, 'language.jsonl')}
    seen.update(dialogue_openings(previous))
    counts = Counter()
    with (out/'language.jsonl').open('x', encoding='utf8') as handle:
        for item in manifest:
            if item['kind'] != 'language':
                continue
            name = item['file']
            archive = checked(data, name, {name: item['sha256']})
            for row in articles(archive, item['lang'], item['source'], remaining=True):
                if row['split'] != 'train':
                    counts['excluded development'] += 1
                    continue
                key = novelty(row)
                if key in seen:
                    counts['repeated prefix'] += 1
                    continue
                seen.add(key)
                counts[row['lang'] + ('-food' if row['food'] else '-general')] += 1
                handle.write(json.dumps(row, ensure_ascii=False)+'\n')
            print(name, dict(counts), flush=True)
    # Never recycle the earlier chat examples as new supervision.
    (out/'dialogues.jsonl').touch(exist_ok=False)
    write(out/'sources.json', manifest)
    write(out/'counts.json', dict(counts))
    write(out/'hashes.json', {p.name: digest(p) for p in sorted(out.iterdir())})


def encode(previous, corpus, out):
    hashes = read(previous/'hashes.json')
    for name, sha in read(corpus/'hashes.json').items():
        checked(corpus, name, {name: sha})
    out.mkdir(exist_ok=False, parents=True)
    for name in ['tokenizer.json', *[k for k in hashes if k.startswith('dev-') and k.endswith('.bin')]]:
        shutil.copyfile(checked(previous, name, hashes), out/name)
    tok = Tokenizer.from_file(str(out/'tokenizer.json'))
    counts = stream(corpus, out, tok)
    if set(counts) != {f'train-{lang}-{topic}' for lang in ('ar', 'en') for topic in ('general', 'food')}:
        raise ValueError('Expected four new training streams only')
    for name, count in read(checked(previous, 'counts.json', hashes)).items():
        if name.startswith('dev-'):
            counts[name] = count
    for name, count in counts.items():
        if (out/(name+'.bin')).stat().st_size != count*2:
            raise ValueError('Unexpected token count')
    write(out/'counts.json', counts)
    write(out/'input.json', dict(corpus=read(corpus/'hashes.json'), previous=hashes))
    write(out/'hashes.json', {p.name: digest(p) for p in sorted(out.iterdir())})
    print(counts, flush=True)


def expand(args):
    prior = read(args.previous/'hashes.json')
    hashes = read(args.tokens/'hashes.json')
    if read(checked(args.tokens, 'input.json', hashes)) != prior:
        raise ValueError('Different original dataset')
    for name in ('language.jsonl', 'dialogues.jsonl', 'sources.json'):
        checked(args.previous, name, prior)
    if not args.encode_only:
        args.corpus.mkdir(exist_ok=False, parents=True)
        for name in ('expand_language.py', 'corpus.py', 'encode_corpus.py', 'experiment.py'):
            shutil.copyfile(Path(__file__).with_name(name), args.corpus/name)
        collect(args.data, args.previous, args.corpus)
    encode(args.tokens, args.corpus, args.output)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for field in ('data', 'previous', 'tokens', 'corpus', 'output'):
        parser.add_argument(field, type=Path)
    parser.add_argument('--encode-only', action='store_true')
    expand(parser.parse_args())
