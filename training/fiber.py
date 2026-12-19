"""Join reported dietary fiber values to the bundled reference by exact food ID."""
from decimal import Decimal
import json
from pathlib import Path
import sys

from foods import records


def dietary_fiber(ids, nutrients, rows):
    unit = [(row['name'], row['unit_name']) for row in nutrients if row['id'] == '1079']
    if unit != [('Fiber, total dietary', 'G')]:
        raise ValueError('Unexpected nutrient definition')
    measured = {}
    for row in rows:
        key = row['fdc_id']
        if key not in ids or row['nutrient_id'] != '1079':
            continue
        value = Decimal(row['amount'])
        if (key in measured or not value.is_finite() or not 0 <= value <= 100
                or value != value.quantize(Decimal('0.01'))):
            raise ValueError('Invalid fiber entry for '+key)
        measured[key] = float(value)
    if not measured:
        raise ValueError('No matching records')
    return measured


if __name__ == '__main__':
    root = Path(__file__).resolve().parents[1]/'assets/data'
    source = sys.argv[1]
    foods = json.loads((root/'nutrition.json').read_text(encoding='utf8'))
    ids = {str(values[0]) for values in foods.values()}
    result = dietary_fiber(ids, records(source, 'nutrient'), records(source, 'food_nutrient'))
    print(len(result), 'of', len(ids), 'foods report fiber')
    (root/'fiber.json').write_bytes((json.dumps(result, sort_keys=True, indent=2)+'\n').encode())
