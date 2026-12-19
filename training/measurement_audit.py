"""Reconstruct field responses from the visible text and a fresh archive scan."""
import argparse
from collections import Counter
from decimal import Decimal
from pathlib import Path
import re

from tokenizers import Tokenizer

from answer_fields import fold
from dialogues import DATA, SYSTEM
from experiment import digest, read, write
from foods import DIGEST, records
from posttrain import encode_turn, load_course

FIELDS = ({'protein': '1003', 'fat': '1004', 'carbohydrate': '1005', 'dietary fiber': '1079'},
          {'بروتين': '1003', 'دهون': '1004', 'كربوهيدرات': '1005', 'ألياف': '1079'})


def database(archive):
    names = {int(r['fdc_id']): (r['description'].strip(), r['food_category_id'])
             for r in records(archive, 'food')}
    facts = {}
    for r in records(archive, 'food_nutrient'):
        key = int(r['fdc_id']), r['nutrient_id']
        if key[1] in FIELDS[0].values():
            if key in facts:
                raise ValueError('Duplicate measurement')
            facts[key] = Decimal(r['amount'])
    return names, facts


def recover(messages, names, facts):
    system, user = messages
    if (system['role'], user['role']) != ('system', 'user'):
        raise ValueError('Invalid conversation')
    prompt, header, *lines = system['content'].splitlines()
    if prompt != SYSTEM or len(lines) != 2:
        raise ValueError('Changed instruction or record count')
    ar = ('USDA per 100 g', 'USDA لكل 100 غ').index(header)
    tags, unit = ('AB', 'أب')[ar], ('g', 'غ')[ar]
    query = user['content']
    tag, = re.findall(r'(?<!\w)(['+tags+r'])(?!\w)', query)
    requested, = [v for label, v in FIELDS[ar].items() if label in query]
    missing = ('unavailable', 'غير مذكور')[ar]
    if missing not in query or 'FDC' not in query:
        raise ValueError('Missing response instructions')
    entries = {}
    for expected, line in zip(tags, lines, strict=True):
        key, title, source, a, b = line.split(' | ')
        number = int(source.removeprefix('FDC '))
        if key != expected or source != f'FDC {number}' or names[number][0] != title:
            raise ValueError('Wrong food reference')
        values = {}
        for text in (a, b):
            label, amount, measure = text.rsplit(' ', 2)
            field = FIELDS[ar][label]
            if (field in values or measure != unit or not re.fullmatch(r'\d+(?:\.\d+)?', amount)
                    or Decimal(amount) != facts[number, field]):
                raise ValueError('Invalid field or unit')
            values[field] = amount
        entries[key] = (number, values)
    i = tags.index(tag)
    target, fields = entries[tag]
    other, extra = entries[tags[1-i]]
    if target == other:
        raise ValueError('Same food')
    answer = f'{fields[requested]} {unit} FDC {target}' if requested in fields else missing
    return dict(answer=answer, lang=('en', 'ar')[ar], position=i, record=target, other=other,
                hidden=requested not in fields, nutrient=requested), requested in extra


def inspect(rows, names, facts, blocked, previous, tokenizer):
    ids, targets, prompts = set(), set(), set()
    sizes, hits, longest, zeros = 0, Counter(), 0, 0
    for row in rows:
        result, distractor = recover(row['messages'], names, facts)
        if (any(row[k] != v for k, v in result.items()) or row['topic'] != 'measurement'
                or row['source'] != 'ledger'):
            raise ValueError('Answer or metadata mismatch')
        title, query = row['messages']
        prompt = (title['content'], query['content'])
        if prompt in prompts or fold(query['content']) in previous:
            raise ValueError('Duplicate input or prior question')
        prompts.add(prompt)
        ids.update([row['record'], row['other']])
        slot = row['record'], row['lang'], row['hidden']
        if slot in targets:
            raise ValueError('Duplicate example')
        targets.add(slot)
        hits[f"hidden={int(row['hidden'])},other={int(distractor)}"] += 1
        zeros += row['answer'].startswith('0 ')
        length = len(encode_turn(tokenizer, row, True)[0])
        sizes += length
        longest = max(longest, length)
    expected = {(k, lang, side) for k in ids for lang in ('en', 'ar') for side in (False, True)}
    if targets != expected or not ids or ids & blocked or len(hits) != 4:
        raise ValueError('Incomplete pairs, excluded records or unbalanced field presence')
    return ids, dict(rows=len(rows), records=len(ids), longest=longest, tokens=sizes,
                     measured_zero=zeros, combinations=dict(hits))


def audit(archive, folder, vocabulary, courses, out):
    if out.exists():
        raise ValueError('Use a fresh report')
    info = read(folder/'manifest.json')
    if (info['archive'] != DIGEST or info['nutrition'] != digest(DATA)
            or any(Path(n).name != n or digest(Path(__file__).with_name(n)) != sha
                   for n, sha in info['code'].items())):
        raise ValueError('Different sources')
    blocked = {row[0] for row in read(DATA).values()}
    prior, inputs = set(), {}
    for course in courses:
        data, meta = load_course(course)
        if meta['vocabulary'] != digest(vocabulary):
            raise ValueError('Different vocabulary')
        inputs[digest(course/'manifest.json')] = {
            k: meta['splits'][k]['sha256'] for k in data if k != 'train'}
        for key, rows in data.items():
            prior.update(fold(m['content']) for row in rows for m in row['messages'] if m['role'] == 'user')
            if key != 'train':
                blocked.update(map(int, re.findall(r'(?<!\d)\d{6}(?!\d)', (course/(key+'.json')).read_text('utf8'))))
    if inputs != info['exclusions'] or sorted(blocked) != info['blocked']:
        raise ValueError('Changed exclusions')
    names, facts = database(archive)
    tokenizer = Tokenizer.from_file(str(vocabulary))
    stats = {}
    for name in ('practice', 'development', 'reserved'):
        path = folder/(name+'.json')
        expected = info['splits'][name]
        if digest(path) != expected['sha256']:
            raise ValueError('Changed split')
        rows = read(path)
        used, stats[name] = inspect(rows, names, facts, blocked, prior, tokenizer)
        for k in used:
            category = names[k][1]
            if category == '3' or {'9': 'development', '12': 'reserved'}.get(category, 'practice') != name:
                raise ValueError('Wrong category')
        if (len(rows) != expected['rows'] or len(used) != expected['foods']
                or Counter(r['nutrient'] for r in rows) != expected['groups']):
            raise ValueError('Incorrect counts')
        blocked.update(used)
        print(name, stats[name])
    write(out, dict(manifest=digest(folder/'manifest.json'), vocab=digest(vocabulary),
                    code=digest(Path(__file__)), stats=stats))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('archive', 'folder', 'vocabulary', 'out'):
        parser.add_argument(name, type=Path)
    parser.add_argument('courses', type=Path, nargs='+')
    audit(**vars(parser.parse_args()))
