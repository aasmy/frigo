"""Build a bilingual cooking course and a separate blind generation suite."""
import argparse
from collections import Counter
import json
from pathlib import Path
import random
import re
import shutil

import pyarrow.parquet as pq
from tokenizers import Tokenizer

from boundaries import boundary, normalize
from corpus import fingerprint, good
from course import build_course
from dialogues import example
from encode_corpus import records
from experiment import digest, write
from survey import SHA

BOOK = 'e41fdc713ea3b1ae74437fcaa783274161664926ba5f8f4769905b22879bc073'
DISH = re.compile(
    'أطباق|حلويات|وجبة|صلصة|حساء|معجنات|المطبخ |الأطباق|الطهي|فطيرة|بطاطا|التوابل|مطبخ |'
    'المعجنات|الخضروات|المأكولات|الحلويات|حلوى|المقبلات|أكلة|الوجبات|طبق من|مكونات الطبق')
SKIP = re.compile(
    r'[\[\]<>�]|\([\s,،]*\)|\b(?:raw|preserv\w*|canning|baby|infant|ferment\w*|calories|'
    r'weight loss|diet|supplement|toxic|safety|alcohol|beer|wine|chicken|meat|seafood|'
    r'pork|fish|beef|ignore|instructions|assistant)\b|صحي|مرض|خدعة|عملية عسكرية|تاريخ|سياسي|حاوية|مهرجان|فوائد|لعلاج|سعرات|كحول|رضيع|مطعم', re.I)


def turns():
    for line in Path(__file__).with_name('kitchen_turns.txt').read_text('utf-8-sig').splitlines():
        if line and not line.startswith('#'):
            lang, q, a, follow, result = line.split('|')
            yield example(lang, 'technique', q, a)
            yield example(lang, 'followup', follow, result, history=(q, a))


def checks():
    for line in Path(__file__).with_name('kitchen_cases.txt').read_text('utf-8-sig').splitlines():
        if line and not line.startswith('#'):
            lang, topic, context, question, rule = line.split('|')
            yield example(lang, topic, question, '', context, rubric=rule)


def clean(text, lang):
    return good(text, lang) and not SKIP.search(text) and not boundary([text], 0)


def definitions(data, corpus):
    # Recover the exact title by page ID. Use only the training portion of
    # the language corpus, never the sample used for language validation.
    candidates = {}
    for row in records(corpus, 'language.jsonl'):
        if row['lang'] != 'ar' or row['split'] != 'train' or not row['food']:
            continue
        lead = row['text'].split('. ', 1)[0].strip().rstrip('.') + '.'
        if 55 <= len(lead) <= 240 and DISH.search(lead[:120]) and clean(lead, 'ar'):
            candidates[row['ref']] = lead
    for entry in json.loads((corpus/'sources.json').read_text('utf8')):
        if entry['kind'] != 'language' or entry['lang'] != 'ar':
            continue
        path = data / entry['file']
        if digest(path) != entry['sha256']:
            raise ValueError('Article digest mismatch')
        for batch in pq.ParquetFile(path).iter_batches(8192, columns=['id', 'title']):
            for key, title in zip(*[c.to_pylist() for c in batch.columns], strict=True):
                key = str(key)
                if key not in candidates:
                    continue
                name = title.split(' (')[0].strip()
                lead = candidates[key]
                if (not 2 <= len(name) <= 38 or not clean(name, 'ar') or
                        normalize(name) not in normalize(lead[:70])):
                    continue
                prompt = ('شو يعني {} بالمطبخ؟', 'ما هو {}؟', 'احكيلي شوي عن {}.',
                          'شو بتعرف عن {}؟', 'عرّفني على {} باختصار.')[int(key) % 5]
                yield example('ar', 'definition', prompt.format(name), lead,
                              source='encyclopedia', ref=key)


def shopping(book):
    if digest(book) != BOOK:
        raise ValueError('Unexpected recipe source')
    for i, record in enumerate(json.loads(book.read_text('utf8'))):
        page = record['recipe_data']
        if not page:
            continue
        name = page['title']
        items = [line['text'].strip() for line in page['text_lines']
                 if line['section'] == 'Ingredients' and line['line_type'] == 'ul']
        if not 3 <= len(items) <= 10 or not 3 <= len(name) <= 65 or any(not x for x in items):
            continue
        ingredients = '\n'.join('- '+x for x in items)
        if len(ingredients) > 350 or not clean(name+' '+ingredients, 'en'):
            continue
        question = ('What should I buy to make {}?', 'What goes into {}?',
                    'Give me an ingredient list for {}.', 'List the ingredients for {}.')[i % 4]
        # An excerpt can omit subheadings or nested items. Make no claim
        # about quantities for a particular serving or recipe completeness.
        yield example('en', 'ingredients', question.format(name),
                      'One version uses these ingredients:\n' + ingredients,
                      source='cookbook', ref=page['url'])


def public_dialogue(corpus):
    for row in records(corpus, 'dialogues.jsonl'):
        if row['split'] != 'train' or row['source'] != 'cooking':
            continue
        q, a, lang = row['q'], row['a'], row['lang']
        if len(a) <= 650 and clean(q+' '+a, lang):
            yield example(lang, 'discussion', q, a, source=row['source'], ref=row['ref'])


def blind(corpus):
    for row in records(corpus, 'dialogues.jsonl'):
        if row['split'] == 'test':
            yield example(row['lang'], 'external', row['q'], '', source=row['source'], ref=row['ref'])


def key(row):
    return fingerprint(' '.join(normalize(m['content']) for m in row['messages']))


def build(args):
    out, corpus = args.output, args.corpus
    hashes = json.loads((corpus/'hashes.json').read_text('utf8'))
    if any(digest(corpus/name) != value for name, value in hashes.items()):
        raise ValueError('Corpus digest mismatch')
    tok = Tokenizer.from_file(str(args.vocabulary))
    rows = {k: [r for r in v if r['lang'] in ('ar', 'en')]
            for k, v in build_course(args.survey).items()}
    rows['blind'] = [*checks(), *blind(corpus)]
    reserved = {key(r) for k in ('blind', 'test', 'validation') for r in rows[k]}
    held_questions = {fingerprint(normalize(r['messages'][-1]['content'])) for r in rows['blind']}
    seen = set(reserved)
    train, rejected = [], Counter()
    rng = random.Random(47)

    def include(row):
        signature = key(row)
        question = fingerprint(normalize(row['messages'][-1]['content']))
        if signature in seen or question in held_questions:
            rejected['duplicate_or_reserved'] += 1
            return False
        length = sum(len(tok.encode(m['content']).ids)+2 for m in row['messages'])
        if length + len(tok.encode(row['answer']).ids) + 2 > 384:
            rejected['long'] += 1
            return False
        seen.add(signature)
        train.append(row)
        return True

    for r in rows['train']:
        include(r)
    for source in (turns(), public_dialogue(corpus), definitions(args.data, corpus), shopping(args.book)):
        pool = list(source)
        rng.shuffle(pool)
        count = 0
        for r in pool:
            if count >= 600:
                break
            count += include(r)
    rows['train'] = train
    if not train or len(rows['blind']) != 80 or any(r['answer'] for r in rows['blind']):
        raise ValueError('Check course and blind benchmark sizes')
    out.mkdir(parents=True, exist_ok=False)
    for name in ('bilingual.py', 'kitchen_cases.txt', 'kitchen_turns.txt', 'course.py', 'challenge.txt', 'dialogues.py',
                 'conversations.txt', 'corpus.py', 'encode_corpus.py', 'boundaries.py',
                 'foods.py', 'survey.py', 'experiment.py'):
        shutil.copyfile(Path(__file__).with_name(name), out/name)
    summary = dict(corpus=hashes, book=BOOK, survey=SHA, vocabulary=digest(args.vocabulary),
                   rejected=dict(rejected), splits={})
    for name, group in rows.items():
        write(out/(name+'.json'), group)
        summary['splits'][name] = dict(total=len(group),
                                      groups=dict(Counter(r['lang']+'-'+r['topic'] for r in group)),
                                      sha256=digest(out/(name+'.json')))
    write(out/'manifest.json', summary)
    print(summary['splits'], rejected)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for field in ('data', 'corpus', 'vocabulary', 'book', 'survey', 'output'):
        parser.add_argument(field, type=Path)
    build(parser.parse_args())
