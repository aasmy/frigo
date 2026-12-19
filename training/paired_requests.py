"""Prepare licensed paired requests for a narrow cooking intent experiment."""
import argparse
from collections import Counter
import json
from pathlib import Path
import re
import shutil

from boundaries import normalize
from corpus import good
from experiment import digest, write
from response_checks import risk_response

# Reserve original test prompts before any other partition, even on partial collisions.
PARTITIONS = ('test', 'validation', 'train')
LOCALES = ('en-US', 'ar-SA')
TARGETS = ('cooking_recipe', 'takeaway_order', 'takeaway_query', 'iot_coffee')
CONTACT = re.compile(r'\d{5}|(?:address|passcode|card number|phone number|deliver to|عنواني|رقم هاتف|رقم جوال|كلمة السر)')


def clean(text, lang):
    text = normalize(text)
    return (3 <= len(text) <= 260 and good(text, lang) and not CONTACT.search(text)
            and not risk_response([text], 2 if lang == 'ar' else 0))


def key(text):
    return ' '.join(re.findall(r'\w+', normalize(text)))


def extract(path, locale, split):
    import pyarrow.parquet as pq

    columns = ['id', 'locale', 'partition', 'intent', 'utt']
    data = pq.read_table(path, columns=columns)
    labels = json.loads(data.schema.metadata[b'huggingface'])['info']['features']['intent']['names']
    expected = 'dev' if split == 'validation' else split
    result = {}
    for row in data.to_pylist():
        if row['partition'] != expected or row['locale'] != locale or row['id'] in result:
            raise ValueError('Invalid partition, locale or duplicate ID')
        if not 0 <= row['intent'] < len(labels):
            raise ValueError('Missing intent label')
        result[row['id']] = (labels[row['intent']], row['utt'])
    return result


def pair(en, ar):
    if en.keys() != ar.keys():
        raise ValueError('Missing translation')
    for uid in sorted(en, key=int):
        label, text = en[uid]
        if label != ar[uid][0]:
            raise ValueError('Different intent for the same prompt')
        if label in TARGETS:
            yield dict(id=uid, intent=label, en=text, ar=ar[uid][1])


def select(groups):
    seen, ids, rows = set(), set(), {}
    counts = Counter()
    for split in PARTITIONS:
        rows[split] = []
        for row in groups[split]:
            if row['id'] in ids:
                raise ValueError('Prompt ID overlaps partitions')
            ids.add(row['id'])
            keys = {(lang, key(row[lang])) for lang in ('en', 'ar')}
            repeated = bool(keys & seen)
            seen.update(keys)
            if repeated:
                counts[split+'-duplicate'] += 1
            elif not all(clean(row[lang], lang) for lang in ('en', 'ar')):
                counts[split+'-filtered'] += 1
            else:
                rows[split].append(row)
    return rows, dict(counts)


def build(source, out):
    manifest = source/'manifest.json'
    entries = json.loads(manifest.read_text('utf-8-sig'))
    files = {r['file']: r for r in entries}
    needed = {f'{lang}/{split}/0000.parquet' for lang in LOCALES for split in PARTITIONS}
    if set(files) != needed | {'CITATION.cff', 'LICENSE', 'README.md'} or len(entries) != len(files):
        raise ValueError('Incomplete source manifest')
    for name, info in files.items():
        path = source/name
        if (not path.resolve().is_relative_to(source.resolve()) or info['license'] != 'CC-BY-4.0'
                or path.stat().st_size != info['bytes'] or digest(path) != info['sha256']):
            raise ValueError('Invalid source or license')
    groups = {split: list(pair(*(extract(source/lang/split/'0000.parquet', lang, split)
                                 for lang in LOCALES))) for split in PARTITIONS}
    rows, rejected = select(groups)
    out.mkdir(parents=True, exist_ok=False)
    for name in ('LICENSE', 'CITATION.cff', 'README.md'):
        shutil.copyfile(source/name, out/name)
    shutil.copyfile(manifest, out/'sources.json')
    for name in ('paired_requests.py', 'corpus.py', 'boundaries.py', 'response_checks.py', 'experiment.py'):
        shutil.copyfile(Path(__file__).with_name(name), out/name)
    stats = {}
    for split, cases in rows.items():
        write(out/(split+'.json'), cases)
        stats[split] = dict(input_pairs=len(groups[split]), retained=len(cases),
                            intents=dict(Counter(c['intent'] for c in cases)))
    meta = dict(groups=stats, rejected=rejected, locales=LOCALES,
                changes='Selected intents, screened both texts and removed repeated prompts by pair.',
                files={p.name: digest(p) for p in sorted(out.iterdir())})
    write(out/'manifest.json', meta)
    print(stats, rejected)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('source', type=Path)
    parser.add_argument('out', type=Path)
    args = parser.parse_args()
    build(args.source, args.out)
