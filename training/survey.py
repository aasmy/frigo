"""Verified survey reference records for research and exact serving queries."""
import re
from collections import defaultdict
from dataclasses import dataclass
from decimal import Decimal

from foods import records

URL = 'https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_survey_food_csv_2024-10-31.zip'
SHA = '5ccc25ec2777a8982fbb61378a42f415316173eb11e48c9a8ba4cb19f5a4f29c'
# The survey food_nutrient CSV uses nutrient_nbr, even though the column is
# named nutrient_id. Verify those numbers against the nutrient dictionary.
FIELDS = {'208': ('1008', 'KCAL'), '203': ('1003', 'G'),
          '205': ('1005', 'G'), '204': ('1004', 'G')}


@dataclass(frozen=True)
class Food:
    fdc: str
    title: str
    category: str
    values: tuple[Decimal, ...]


def read_survey(path):
    codes = {r['nutrient_nbr']: (r['id'], r['unit_name']) for r in records(path, 'nutrient', SHA)}
    if any(codes.get(code) != expected for code, expected in FIELDS.items()):
        raise ValueError('Unexpected nutrient dictionary')
    nutrients = defaultdict(dict)
    for row in records(path, 'food_nutrient', SHA):
        code, key = row['nutrient_id'], row['fdc_id']
        if code not in FIELDS:
            continue
        value = Decimal(row['amount'])
        if not value.is_finite() or value < 0 or code in nutrients[key]:
            raise ValueError('Invalid or duplicate nutrient')
        nutrients[key][code] = value
    result = {}
    for row in records(path, 'food', SHA):
        key = row['fdc_id']
        if len(nutrients[key]) != len(FIELDS):
            continue
        title = row['description'].strip()
        if key in result or not title or not key.isdigit():
            raise ValueError('Invalid survey identity')
        result[key] = Food(key, title, row['food_category_id'],
                           tuple(nutrients[key][code] for code in FIELDS))
    if len(result) != 5431 or result['2705385'].values != tuple(map(Decimal, ('61', '3.27', '4.63', '3.2'))):
        raise ValueError('Survey sentinel mismatch')
    return result


class Survey:
    def __init__(self, foods):
        self.foods = foods
        self.names = {}
        for food in foods.values():
            name = food.title.casefold()
            if name in self.names:
                raise ValueError('Ambiguous survey description')
            self.names[name] = food.fdc

    def lookup(self, query):
        """Only accept the complete description or a bare record code."""
        key = re.fullmatch(r'(?:usda\s+)?fdc\s*#?\s*(\d+)', query.casefold())
        return self.foods.get(key[1] if key else self.names.get(query.casefold()))
