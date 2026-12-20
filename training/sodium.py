"""Extract sodium in milligrams for exactly the bundled food IDs."""
from decimal import Decimal, InvalidOperation
import json
from pathlib import Path
import sys

from foods import records


def sodium_mg(ids, nutrients, rows):
    definition = [(r['name'], r['unit_name']) for r in nutrients if r['id'] == '1093']
    if definition != [('Sodium, Na', 'MG')]:
        raise ValueError('Unexpected sodium definition')
    values = {}
    for row in rows:
        key = row['fdc_id']
        if key not in ids or row['nutrient_id'] != '1093':
            continue
        try:
            amount = Decimal(row['amount'])
        except InvalidOperation as error:
            raise ValueError('Malformed sodium entry for ' + key) from error
        if (key in values or not amount.is_finite() or not 0 <= amount <= 100000
                or amount != amount.to_integral_value()):
            raise ValueError('Invalid sodium entry for ' + key)
        values[key] = int(amount)
    if not ids or values.keys() != ids:
        raise ValueError('Incomplete sodium data')
    return values


if __name__ == '__main__':
    root = Path(__file__).resolve().parents[1] / 'assets/data'
    source = sys.argv[1]
    foods = json.loads((root / 'nutrition.json').read_text(encoding='utf8'))
    ids = {str(values[0]) for values in foods.values()}
    result = sodium_mg(ids, records(source, 'nutrient'), records(source, 'food_nutrient'))
    (root / 'sodium.json').write_bytes((json.dumps(result, sort_keys=True, indent=2)+'\n').encode())
    print(len(result), 'foods with sodium in mg per 100 g')
