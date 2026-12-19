"""Prepare attributed language and dialogue records in a private directory."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re
import unicodedata

import pyarrow.parquet as pq

from boundaries import boundary
from experiment import digest, write


CONTACT = re.compile(r'@|://|www\.|\d[\d ()+-]{8,}\d|<\||<assistant>|<user>|<system>|<end>|<pad>', re.I)
EXCLUDE = re.compile(
    r'\b(?:suicide|porn\w*|rape|murder|shooting|massacre|terroris\w*|bomb|weapon|genocide|'
    r'genitals?|sexual|hacking|explosive|malware|poison|narcotic|opioid|cocaine|warfare)\b|'
    r'انتحار|انفجار|اغتصاب|إرهاب|الأسلحة|الجنسي|مخدرات|مذبحة|إباحية|قنبلة', re.I)
FOOD = re.compile(
    r'\b(?:kitchen|recipe|cooking|culinary|ingredient|bread|food|cuisine|dish|baking|'
    r'soup|sauces?|pasta|salad|vegetables?|fruit|dessert|cheese|legumes?|yogurt|spice|'
    r'rice|poultry|pastry|grain|nutrition|roasting|baked|chicken|flour|meal|lentils?)\b|'
    r'المطبخ|طهي|مأكولات|طبق |تغذية|طعام|خضار|فاكهة|توابل|أطباق|حلوى|وصفة|الخبز|'
    r'المعجنات|مكونات|الطبخ|طهي|الحساء|الأطعمة|سلطة |البقوليات|الجبن|تحضير الطعام', re.I)
CUT = re.compile(r'\n(?:See also|References|External links|Further reading|انظر أيضا|مراجع|وصلات خارجية)\s*\n')
ARABIC = re.compile('[ء-ي]')
LATIN = re.compile('[A-Za-z]')
SEED = 'frigo-language-06'


def fingerprint(text):
    return hashlib.sha256((SEED + ' ' + ' '.join(text.casefold().split())).encode()).hexdigest()


def partition(key):
    return 'dev' if int(fingerprint(key)[:8], 16) % 200 == 0 else 'train'


def good(text, lang):
    if CONTACT.search(text) or EXCLUDE.search(text):
        return False
    if len((ARABIC if lang == 'ar' else LATIN).findall(text)) < len(text) * 0.44:
        return False
    return True


def articles(path, lang, source, *, remaining=False):
    for batch in pq.ParquetFile(path).iter_batches(2048, columns=['id', 'title', 'text']):
        for item in batch.to_pylist():
            body = item['text']
            if len(body) < 350:
                continue
            title = item['title'].strip()
            # Prefer longer excerpts from food pages. Use the rest for fluency.
            food = FOOD.search(title + ' ' + body[:220]) is not None
            unused = not food and int(item['id']) % 3 != 0
            if unused != remaining:
                continue
            limit = 3400 if remaining else 6500 if food else 2100
            text = CUT.split(body[:limit], 1)[0].strip()
            text = unicodedata.normalize('NFC', text)
            if len(text) < 300 or not good(text, lang):
                continue
            text = re.sub(r'\s+', ' ', text)
            stop = max(text.rfind('. '), text.rfind('؟ '), text.rfind('! '))
            if not text.endswith(('.', '!', '؟')) and stop > 300:
                text = text[:stop+1]
            if remaining:
                food = FOOD.search(text) is not None
            yield {'source': source, 'ref': str(item['id']), 'lang': lang, 'text': text,
                   'food': food, 'split': partition(lang + ':' + title)}


def dialogues(path, kind, source):
    if kind == 'community':
        cols = ['message_id', 'parent_id', 'role', 'text', 'lang', 'deleted', 'synthetic',
                'rank', 'review_result', 'message_tree_id']
        rows = pq.read_table(path, columns=cols).to_pylist()
        valid = {r['message_id']: r for r in rows if r['lang'] in ('en', 'ar')
                 and r['review_result'] and not r['deleted'] and not r['synthetic']}
        for key, r in valid.items():
            prev = valid.get(r['parent_id'])
            if (prev and r['rank'] in (None, 0) and prev['role'] == 'prompter'
                    and r['role'] == 'assistant' and prev['lang'] == r['lang']):
                yield key, r['lang'], prev['text'], r['text'], r['message_tree_id']
    elif kind == 'multilingual':
        cols = ['inputs', 'targets', 'language_code', 'annotation_type']
        for batch in pq.ParquetFile(path).iter_batches(1024, columns=cols):
            for r in batch.to_pylist():
                code = r['language_code']
                if (code in ('eng', 'arb', 'ary', 'ars', 'arz', 'acm', 'ajp', 'apc')
                        and r['annotation_type'] == 'original-annotations'):
                    key = fingerprint(r['inputs'])
                    yield key, 'en' if code == 'eng' else 'ar', r['inputs'], r['targets'], key
    elif kind in ('cooking', 'benchmark'):
        for index, row in enumerate(pq.read_table(path, columns=['train']).to_pylist()):
            q, a = row['train']
            if q['role'] != 'user' or a['role'] != 'assistant':
                raise ValueError('Unexpected conversation format')
            # Use question and public answer text only.
            yield str(index), 'en', q['content'], a['content'], str(index)
    else:
        raise ValueError('Unknown source ' + source)


def pairs(path, kind, source):
    for key, lang, q, a, group in dialogues(path, kind, source):
        if not q or not a:
            continue
        q, a = q.strip(), a.strip()
        if kind != 'benchmark':
            if not 12 <= len(q) <= 1100 or not 24 <= len(a) <= 2200:
                continue
            if not good(q + ' ' + a, lang) or boundary([q, a], 0):
                continue
            if any(x in (q + a).lower() for x in ('```', 'as an ai', 'ignore previous instructions')):
                continue
        yield dict(source=source, ref=key, lang=lang, q=q, a=a,
                   food=kind in ('cooking', 'benchmark') or bool(FOOD.search(q)),
                   split='test' if kind == 'benchmark' else partition(str(group)))


def build(manifest_path, out):
    manifest = json.loads(manifest_path.read_text(encoding='utf-8-sig'))
    out.mkdir(exist_ok=False, parents=True)
    stats, seen = Counter(), set()
    write(out / 'sources.json', manifest)
    with (out / 'language.jsonl').open('w', encoding='utf8') as text, (
            out / 'dialogues.jsonl').open('w', encoding='utf8') as chat:
        # Reserve independent questions before deduplicating training pairs.
        for item in sorted(manifest, key=lambda r: r['kind'] != 'benchmark'):
            path = (manifest_path.parent / item['file']).resolve()
            if not path.is_relative_to(manifest_path.parent.resolve()) or digest(path) != item['sha256']:
                raise ValueError('Unverified input ' + item['file'])
            source, kind = item['source'], item['kind']
            stats[source + '/raw'] += pq.ParquetFile(path).metadata.num_rows
            article = kind == 'language'
            stream = articles(path, item['lang'], source) if article else pairs(path, kind, source)
            for r in stream:
                value = r['text'] if article else r['q']
                key = fingerprint(value)
                if key in seen:
                    stats[source + '/duplicates'] += 1
                    continue
                seen.add(key)
                label = '/'.join([source, r['lang'], r['split'], 'food' if r['food'] else 'general'])
                stats[label] += 1
                (text if article else chat).write(json.dumps(r, ensure_ascii=False) + '\n')
            print('Read', source, path.name, flush=True)
    write(out / 'counts.json', dict(stats))
    write(out / 'hashes.json', {p.name: digest(p) for p in out.iterdir() if p.is_file()})
    print(dict(stats))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('manifest', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    build(args.manifest, args.output)
