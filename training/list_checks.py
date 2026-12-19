"""Paired, evaluation-only list differences from reviewed bilingual records."""
import argparse
from pathlib import Path
import random
import re
import shutil

from arabic_book import LICENSE, REVIEWED
from boundaries import normalize
from dialogues import example
from experiment import digest, read, write

ARABIC = '5a39b9f170abef7d6b81b69ef1da93a833c92ab244cb5fc5fc67034820261934'
ENGLISH = 'ca63b64c7c8ba8d2bfdd6a3d525c57a0d84ca252c67a2f722b7fd787713a0982'


def pair(lists, translations):
    english = {}
    for line in translations:
        if not line or line.startswith('#'):
            continue
        key, dish, *items = line.split('|')
        uid = int(key)
        if uid in english or not dish.strip() or not all(x.strip() for x in items):
            raise ValueError('Invalid translation')
        english[uid] = dish, items
    if set(english) != {r['revision'] for r in lists} or len(english) != len(lists):
        raise ValueError('Different recipe revisions')
    for row in lists:
        uid = row['revision']
        dish, items = english[uid]
        if row['license'] != LICENSE or len(items) != len(row['items']) or len(items) < 3:
            raise ValueError('Missing license or ingredients')
        for ar, en in zip(row['items'], items, strict=True):
            if (re.findall(r'\d+', ar) != re.findall(r'\d+', en)
                    or ('اختياري' in ar) != ('optional' in en)):
                raise ValueError('Quantity or optional marker changed')
        yield uid, {'en': (dish, items), 'ar': (row['name'], row['items'])}


def cases(uid, recipes):
    rng = random.Random(uid)
    n = len(recipes['ar'][1])
    order = rng.sample(range(n), n)
    stock = rng.sample(range(n), n)
    for lang, (dish, items) in recipes.items():
        if len({normalize(s) for s in items}) != n:
            raise ValueError('Ambiguous line')
        ar = lang == 'ar'
        context = ('قائمة الوصفة ' if ar else 'Recipe list for ') + dish + '\n'
        context += '\n'.join('- '+items[i] for i in order)
        question = ('شو السطر الناقص عندي؟ احسب حتى الاختياري. انسخ السطر لحاله أو قل «ولا شي».'
                    if ar else 'Which line am I missing? Include optional items. '
                    'Copy just the line or say "Nothing".')
        for missing in [*range(n), None]:
            previous = ('هاي الأشياء اللي عندي' if ar else 'Here is what I have') + '\n'
            previous += '\n'.join('- '+items[i] for i in stock if i != missing)
            answer = ('ولا شي' if ar else 'Nothing') if missing is None else items[missing]
            yield example(lang, 'list_check', question, answer, context,
                          (previous, 'تمام.' if ar else 'Got it.'), ref=uid, missing=missing)


def build(folder, translations, vocabulary, out):
    from posttrain import encode_turn
    from tokenizers import Tokenizer

    source = folder/'ingredients.json'
    if digest(source) != ARABIC or digest(translations) != ENGLISH:
        raise ValueError('Unreviewed list or translation')
    inputs = read(source)
    if {r['revision'] for r in inputs} != REVIEWED:
        raise ValueError('Unreviewed source')
    rows = [row for uid, data in pair(inputs, translations.read_text('utf-8-sig').splitlines())
            for row in cases(uid, data)]
    tok = Tokenizer.from_file(str(vocabulary))
    lengths = [len(encode_turn(tok, row, True)[0]) for row in rows]
    out.mkdir(exist_ok=False, parents=True)
    write(out/'checks.json', rows)
    for original in (source, translations, Path(__file__), Path(__file__).with_name('arabic_book.py')):
        shutil.copyfile(original, out/original.name)
    meta = dict(purpose='evaluation only', vocabulary=digest(vocabulary),
        changes='Translated the reviewed ingredient lists, shuffled both lists and omitted zero or one line.',
        attribution='Arabic Wikibooks contributors, revision and history links in ingredients.json',
        license=LICENSE, count=len(rows), max_tokens=max(lengths),
        files={p.name: digest(p) for p in out.iterdir()})
    write(out/'manifest.json', meta)
    print('Cases', len(rows), 'maximum tokens', max(lengths))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('folder', 'translations', 'vocabulary', 'out'):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    build(args.folder, args.translations, args.vocabulary, args.out)
