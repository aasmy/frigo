"""Build a small exact-name reference from USDA SR Legacy per 100 g values."""
import json
import re
import sys
from pathlib import Path

from foods import records

# Curated aliases for names whose food form is unambiguous in the editor.
ALIASES = {
    167746: 'lemon|lemons', 168155: 'lime|limes', 169097: 'orange|oranges',
    168153: 'green kiwi|green kiwifruit', 169124: 'pineapple|pineapples',
    171688: 'apple|apples', 171705: 'avocado|avocados',
    170026: 'potato|potatoes', 170457: 'tomato|tomatoes|roma tomatoes|roma tomato',
    170000: 'onion|onions|yellow onion|yellow onions',
    169291: 'zucchini|courgette', 168409: 'cucumber|cucumbers',
    169228: 'eggplant|eggplants|aubergine', 169231: 'ginger|ginger root',
    169247: 'romaine lettuce', 169248: 'iceberg lettuce',
    170108: 'red bell pepper|red bell peppers', 170427: 'green bell pepper|green bell peppers',
    168462: 'spinach|baby spinach', 169251: 'white mushrooms|white mushroom',
    169387: 'arugula|rocket', 169910: 'mango|mangoes|mangos',
    174683: 'red grapes|green grapes|grapes', 169928: 'yellow peach|yellow peaches',
    171077: 'skinless boneless chicken breast|boneless skinless chicken breast|chicken breast|chicken breasts',
    171287: 'egg|eggs|large eggs', 170567: 'almond|almonds',
    171413: 'olive oil', 169640: 'honey', 173414: 'cheddar cheese|cheddar',
    173410: 'salted butter', 173430: 'unsalted butter',
    171267: '2% milk', 170894: 'plain nonfat greek yogurt',
    171304: 'plain whole milk greek yogurt', 168927: 'dry pasta|dry penne pasta',
}
NUTRIENTS = ['1008', '1003', '1005', '1004']


def generate(path):
    names, values = {}, {}
    for food in records(path, 'food'):
        key = int(food['fdc_id'])
        desc = food['description'].lower()
        aliases = set(ALIASES.get(key, '').split('|')) - {''}
        if food['food_category_id'] in ('9', '11') and re.fullmatch('[a-z -]+, raw', desc):
            name = desc.split(',')[0]
            aliases.add(name)
            if name.endswith('ies'):
                aliases.add(name[:-3] + 'y')
            elif name.endswith('shes'):
                aliases.add(name[:-2])
            elif name.endswith('s') and not name.endswith(('ss', 'us', 'is', 'es')):
                aliases.add(name[:-1])
        if not aliases:
            continue
        for name in sorted(aliases):
            if name in names and names[name] != key:
                raise ValueError('Ambiguous alias ' + name)
            names[name] = key
        values[key] = {}
    for record in records(path, 'food_nutrient'):
        key = int(record['fdc_id'])
        nutrient = record['nutrient_id']
        if key in values and nutrient in NUTRIENTS:
            values[key][nutrient] = float(record['amount'])
    packaged = {171413, 169640, 173414, 173410, 173430, 171267, 170894, 171304, 168927, 170567}
    rows = {name: [key, key not in packaged] + [values[key][n] for n in NUTRIENTS]
            for name, key in names.items() if set(values[key]) == set(NUTRIENTS)}
    if not set(ALIASES).issubset({v[0] for v in rows.values()}):
        raise ValueError('A reviewed record is missing')
    print(len(rows), 'aliases for', len({v[0] for v in rows.values()}), 'foods')
    return rows


if __name__ == '__main__':
    out = Path(__file__).resolve().parents[1] / 'assets/data/nutrition.json'
    out.write_bytes(json.dumps(generate(sys.argv[1]), sort_keys=True, indent=2).encode() + b'\n')
