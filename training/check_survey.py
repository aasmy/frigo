"""Exercise the serving path against every eligible survey ID using independent integer arithmetic."""
import argparse
import json
import re
from decimal import Decimal
from collections import Counter, defaultdict

from foods import records
from kitchen import answer
from survey import SHA, Survey, read_survey


def check(path):
    survey = Survey(read_survey(path))
    expected = defaultdict(dict)
    for row in records(path, 'food_nutrient', SHA):
        if row['nutrient_id'] in ('208', '203', '205', '204'):
            expected[row['fdc_id']][row['nutrient_id']] = row['amount']
    counts = Counter()
    if set(expected) != set(survey.foods):
        raise ValueError('Coverage mismatch')

    def no_generation(_):
        raise ValueError('Unexpected generation')

    for key, food in survey.foods.items():
        if survey.lookup(food.title) != food:
            raise ValueError('Wrong survey description')
        for grams in (50, 100, 175):
            text = answer({'prompt': f'calories in {grams} g of FDC {key}'}, no_generation, survey)
            prefix = f'{food.title} (survey estimate), {grams} g ≈ '
            if not text.startswith(prefix) or not text.endswith('USDA FDC ' + key):
                raise ValueError('Wrong source ' + key)
            values = re.findall(r'<?\d+(?:\.\d+)?', text[len(prefix):].split('\n')[0])
            if len(values) != 4:
                raise ValueError('Missing values')
            for code, display in zip(('208', '203', '205', '204'), values):
                raw = expected[key][code]
                integer, _, fraction = raw.partition('.')
                denominator = 10 ** len(fraction)
                scaled = int(integer + fraction) * grams
                hundredths = (2 * scaled + denominator) // (2 * denominator)
                target = f'{hundredths // 100}.{hundredths % 100:02d}'.rstrip('0').rstrip('.')
                if not hundredths and scaled:
                    target = '<0.01'
                if display != target:
                    raise ValueError((key, grams, code, display, target))
                counts['values'] += 1
            counts['requests'] += 1
        counts['records'] += 1
    ids = sorted(expected)
    for i, left in enumerate(ids):
        right = ids[(i+1) % len(ids)]
        for field, code in enumerate(('208', '203', '205', '204')):
            a, b = Decimal(expected[left][code]), Decimal(expected[right][code])
            for low in (False, True):
                winner = None if a == b else 'A' if (a < b) == low else 'B'
                for lang, question in enumerate((
                        f"Which has {'less' if low else 'more'} "
                        f"{('energy', 'protein', 'carbs', 'fat')[field]}, FDC {left} or FDC {right}?",
                        f"¿Cuál tiene {'menos' if low else 'más'} "
                        f"{('energía', 'proteína', 'carbohidratos', 'grasa')[field]}, FDC {left} o FDC {right}?",
                        f"شو فيه {('طاقة', 'بروتين', 'كربوهيدرات', 'دهون')[field]} "
                        f"{'أقل' if low else 'أكتر'}، FDC {left} ولا FDC {right}؟")):
                    text = answer({'prompt': question}, no_generation, survey)
                    head, first, second = text.splitlines()
                    if winner is None:
                        if not head.startswith(('Equal', 'Igual', 'نفس القيمة')[lang]):
                            raise ValueError('Expected a tie')
                    elif head.split(' · ')[1] != winner:
                        raise ValueError('Wrong choice '+question)
                    unit = (('kcal', 'kcal', 'سعرة') if field == 0 else ('g', 'g', 'غ'))[lang]
                    for line, key, value in ((first, left, a), (second, right, b)):
                        if not line.endswith(f' · {value:f} {unit} · USDA FDC {key}'):
                            raise ValueError('Wrong amount, unit or source')
                    counts['comparisons'] += 1
                    counts['ties'] += winner is None
    return dict(counts)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('survey')
    print(json.dumps(check(parser.parse_args().survey)))
