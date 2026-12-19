"""Conservative two-food comparisons from verified values on a common mass basis."""
import re
from decimal import Decimal

from boundaries import normalize
from dialogues import FOODS

NUTRIENTS = (('energy', 'calories', 'energia', 'calorias', 'طاقة', 'سعرات'),
             ('protein', 'proteina', 'بروتين'),
             ('carbs', 'carbohydrates', 'carbohidratos', 'كربوهيدرات'),
             ('fat', 'grasa', 'دهون'))
METRICS = {name: i for i, names in enumerate(NUTRIENTS) for name in names}
PROMPT = re.compile(
    r'(?:(?:which (?:one )?has|what has) (more|less|fewer)|'
    r'¿?(?:cual|que) tiene (mas|menos)|'
    r'(?:شو|مين|اي خيار|ايهما) (?:فيه )?(اكتر|اكثر|اقل)) '
    r'(\w+)[,:، ]+(.+?) (?:or|vs\.?|o|او|ولا) (.+?)\s*[?؟]?$')
ARABIC = re.compile(r'(?:شو|مين|اي خيار|ايهما) (?:فيه )?(\w+) (اكتر|اكثر|اقل)[،: ]+'
                    r'(.+?) (?:او|ولا) (.+?)\s*[?؟]?$')
HEADINGS = (('More', 'Less', 'Equal'), ('Más', 'Menos', 'Igual'), ('أكتر', 'أقل', 'نفس القيمة'))
BASIS = (('raw', 'survey estimate'), ('en crudo', 'estimación de encuesta'),
         ('نيء', 'تقدير المسح الغذائي'))
PER = ('per 100 g', 'por 100 g', 'لكل 100 غ')


def comparison(text, aliases, survey):
    text = normalize(text)
    match = PROMPT.fullmatch(text)
    if match:
        en, es, ar, name, left, right = match.groups()
        direction = en or es or ar
        lang = 0 if en else 1 if es else 2
    elif match := ARABIC.fullmatch(text):
        name, direction, left, right = match.groups()
        lang = 2
    else:
        return None
    field = METRICS.get(name)
    if field is None:
        return None
    rows = []
    for term in (left, right):
        if re.fullmatch(r'(?:usda )?fdc\s*#?\s*\d+', term) and survey:
            item = survey.lookup(term)
            if not item:
                return None
            rows.append((item.fdc, item.title, item.values[field], 1))
        elif term in aliases or (term.startswith('ال') and term[2:] in aliases and re.fullmatch('[ء-ي]+', term)):
            key = term if term in aliases else term[2:]
            record, _, *values = FOODS[aliases[key]]
            rows.append((str(record), term, Decimal(str(values[field])), 0))
        else:
            return None
    first, second = rows
    if first[0] == second[0] or first[3] != second[3]:
        return None
    low = direction in ('less', 'fewer', 'menos', 'اقل')
    if first[2] == second[2]:
        heading = HEADINGS[lang][2]
    else:
        winner = 'A' if (first[2] < second[2]) == low else 'B'
        heading = HEADINGS[lang][int(low)] + ' · ' + winner
    unit = ('kcal', 'kcal', 'سعرة')[lang] if field == 0 else ('g', 'g', 'غ')[lang]
    metric = NUTRIENTS[field][0] if lang == 0 else (
        ('energía', 'proteína', 'carbohidratos', 'grasa')[field] if lang == 1
        else ('الطاقة', 'البروتين', 'الكربوهيدرات', 'الدهون')[field])
    lines = [f'{heading} · {metric} {PER[lang]} ({BASIS[lang][first[3]]})']
    for letter, (record, title, value, _) in zip('AB', rows, strict=True):
        lines.append(f'{letter} · {title} · {value:f} {unit} · USDA FDC {record}')
    return '\n'.join(lines)
