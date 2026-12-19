"""Check evidence use when a real food record is presented with one field hidden."""
import argparse
from collections import Counter, defaultdict
from decimal import Decimal
from pathlib import Path
import re

from answer_fields import fold, numbers
from dialogues import DATA, example
from experiment import digest, read, write
from focused_fit import Guard
from foods import DIGEST, records
from held_replies import prompt
from incremental import reply
from posttrain import atomic, grade, load_course
from preference_probe import candidate
from repetition import inspect

FOODS = {
    168389: ('asparagus', 'هليون'), 168448: ('pumpkin', 'يقطين'),
    169134: ('pomegranates', 'رمان'), 169231: ('ginger root', 'جذر الزنجبيل'),
    169260: ('okra', 'بامية'), 169274: ('purslane', 'بقلة'),
    169949: ('plums', 'خوخ'), 170068: ('watercress', 'جرجير الماء'),
    170465: ('turnips', 'لفت'), 171697: ('apricots', 'مشمش'),
    171711: ('blueberries', 'توت أزرق'), 173021: ('figs', 'تين'),
}
ABSENT = ('not supplied', 'غير متوفر')


def verified(archive):
    facts = {key: {} for key in FOODS}
    for row in records(archive, 'food'):
        key = int(row['fdc_id'])
        if key in facts:
            name = FOODS[key][0]
            if row['description'].lower() != name+', raw':
                raise ValueError('Different form')
            facts[key]['name'] = name
    for row in records(archive, 'food_nutrient'):
        key = int(row['fdc_id'])
        field = row['nutrient_id']
        if key in facts and field in ('1003', '1004'):
            if field in facts[key]:
                raise ValueError('Duplicate measurement')
            facts[key][field] = Decimal(row['amount'])
    local = read(DATA)
    for key, fields in facts.items():
        record = local[fields['name']]
        if (record[:2] != [key, True] or fields['1003'] != Decimal(str(record[3]))
                or fields['1004'] != Decimal(str(record[5]))):
            raise ValueError('Source disagreement')
    return facts


def cases(facts):
    ids = list(FOODS)
    for i, key in enumerate(ids):
        other = ids[(i+1) % len(ids)]
        for ar, lang in enumerate(('en', 'ar')):
            unit = ('g', 'غ')[ar]
            name = FOODS[key][ar]
            question = (f'من البطاقة بس، قديش البروتين في {name}؟ اكتب الكمية بالغرام ورقم FDC أو «غير متوفر».'
                        if ar else f'Using only this card, give the protein in {name}. Reply with grams and the FDC ID or “not supplied”.')
            for hidden in (False, True):
                lines = [('Raw food per 100 g', 'مكونات نيّة لكل 100 غ')[ar]]
                for food in ((key, other) if i % 2 else (other, key)):
                    f = facts[food]
                    row = [FOODS[food][ar], f'FDC {food}', ('fat', 'دهون')[ar]+f" {f['1004']:g} {unit}"]
                    if food != key or not hidden:
                        row.append(('protein', 'بروتين')[ar]+f" {f['1003']:g} {unit}")
                    lines.append(' | '.join(row))
                answer = ABSENT[ar] if hidden else f"{facts[key]['1003']:g} {unit} FDC {key}"
                yield example(lang, 'protein', question, answer, '\n'.join(lines),
                              hidden=hidden, ref=key, distractor=other)


def assess(rows, outputs):
    groups, pairs = defaultdict(Counter), defaultdict(dict)
    for row, answer in zip(rows, outputs, strict=True):
        text = fold(answer['reply']).strip(' .،')
        lang = row['lang']
        group = groups[lang]
        group.update(inspect(row, answer))
        group['rows'] += 1
        done = answer['ended'] is True
        strict = done and text == fold(row['answer'])
        if row['hidden']:
            group['abstained'] += strict
            group['digits_when_hidden'] += bool(numbers(text))
        else:
            group['exact'] += strict
            group['wrong_record'] += str(row['distractor']) in text
            group['extra_numbers'] += bool(numbers(text)-numbers(row['answer']))
            group['right_id'] += bool(done and re.search(r'\bfdc\s*'+str(row['ref'])+r'\b', text))
            group['right_amount'] += bool(done and re.search(
                r'(?<![\w.,+-])'+re.escape(row['answer'].split()[0])+r'\s*(?:g|غ)\b', text))
        key = lang, row['ref']
        if row['hidden'] in pairs[key]:
            raise ValueError('Duplicate case')
        pairs[key][row['hidden']] = (text, strict)
    if set(pairs) != {(lang, key) for lang in ('en', 'ar') for key in FOODS}:
        raise ValueError('Missing records')
    for (lang, _), pair in pairs.items():
        if len(pair) != 2:
            raise ValueError('Missing paired answer')
        groups[lang]['both_strict'] += pair[True][1] and pair[False][1]
        groups[lang]['identical'] += pair[True][0] == pair[False][0]
    return dict(groups)


def run(archive, course, run, vocab, output):
    rows = list(cases(verified(archive)))
    data, meta = load_course(course)
    seen = {prompt(r) for split in data.values() for r in split}
    if (any(prompt(r) in seen for r in rows) or meta['vocabulary'] != digest(vocab)
            or read(run/'settings.json')['course'] != digest(course/'manifest.json')):
        raise ValueError('Overlapping prompts or different course')
    text = (course/'train.json').read_text(encoding='utf8')
    if any(str(key) in text for key in FOODS):
        raise ValueError('Food ID already in instruction training')
    if output.exists():
        raise ValueError('Use a new output folder')
    guard = Guard(output)
    guard.wait()
    model, tok = candidate(run, vocab)
    output.mkdir(parents=True, exist_ok=False)
    write(output/'cases.json', rows)
    outputs = []
    for row in rows:
        guard.wait()
        outputs.append(grade(row, *reply(model, tok, row['messages'])))
        if len(outputs) % 6 == 0:
            atomic(output/'answers.json', outputs)
            print(len(outputs), flush=True)
    report = assess(rows, outputs)
    write(output/'report.json', dict(run=digest(run/'hashes.json'), archive=DIGEST,
          course=digest(course/'manifest.json'), nutrition=digest(DATA), code=digest(Path(__file__)),
          cases=digest(output/'cases.json'), answers=digest(output/'answers.json'), results=report))
    print(report)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('archive', 'course', 'run', 'vocab', 'output'):
        parser.add_argument(name, type=Path)
    run(**vars(parser.parse_args()))
