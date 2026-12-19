"""Experimental chat policy and exact nutrition lookups, independent of generation."""
import re
import unicodedata
from decimal import Decimal, ROUND_HALF_UP

from dialogues import FOODS, NAMES, conversation
from survey import Food
from compare import comparison
from salad import simple_salad
from response_checks import degenerate, risk_response
from boundaries import normalize

UNITS = ('g', 'g', 'غ')
LABELS = (('kcal', 'protein', 'carbs', 'fat'),
          ('kcal', 'proteína', 'carbohidratos', 'grasa'),
          ('سعرة', 'بروتين', 'كربوهيدرات', 'دهون'))
ALIASES = {k: k for k, row in FOODS.items() if row[1]}
for line in NAMES:
    for name in line.split('|'):
        ALIASES[name] = line.split('|')[0]
ALIASES.update({'manzanas': 'apple', 'tomates': 'tomato', 'بندورة': 'tomato',
                'تفاحة': 'apple', 'موزة': 'banana', 'plátanos': 'banana'})
COMPARISON_NAMES = {normalize(k): v for k, v in ALIASES.items()}
NUTRIENT = re.compile(r'calor[ií]as?|calories?|kcal|macros?\b|nutrition|energy|energía|protein|proteína|'
                      r'carb(?:s|ohydrates?|ohidratos)?\b|\bfat\b|grasa|سعر(?:ات|ة)?|بروتين|دهون|كربوهيدرات|طاقة|كالوري')
AMOUNT = re.compile(r'(?<![\w.,+-])(\d{1,4}(?:[.,]\d{1,2})?)\s*(?:grams?|gramos?|g|غرام|غ|جرام)\b')
REMOVABLE = re.compile(
    r'\b(?:how|many|much|what|is|the|in|of|for|per|and|about|raw|a|an|has|have|does|'
    r'cuántas|cuántos|cuánta|cuánto|tiene|en|de|y|por|cruda|crudo|'
    r'كم|قديش|في|من|لكل|بكل|ني|نيء|نيئ|طيب|و|والبروتين|السعرات|الدهون|الطاقة|الكربوهيدرات)\b')
UNKNOWN = (
    "I can check a single raw food by weight, for example “calories in 100 g of raw apple”. For a prepared food, check its label or recipe.",
    "Puedo consultar un alimento crudo por peso, por ejemplo «calorías en 100 g de manzana». Para platos preparados, revisa la etiqueta o la receta.",
    "فيني أحسب لمكوّن ني واحد بالوزن، مثلاً «كم سعرة في 100 غ تفاح؟». للأكل الجاهز راجع الملصق أو الوصفة.")
LIMIT = (
    "I can’t verify those restrictions here. Use the filtered recipes and double-check each ingredient.",
    "No puedo verificar esas restricciones. Usa las recetas filtradas y revisa cada ingrediente.",
    "ما فيني أتأكد من هالقيود. استخدم الوصفات المفلترة وتأكد من كل مكوّن.")


def clean(text):
    if not isinstance(text, str) or '<|' in text or '|>' in text:
        raise ValueError('invalid text')
    return re.sub('[ً-ْـ]', '', unicodedata.normalize('NFKC', text)).strip()


def language(text, system):
    if re.search('[ء-ي]', text):
        return 2
    if re.search(r'[¿¡ñáéíóú]|\b(?:tengo|dosis|medicina|alergia|tiene|quiero|respirar|hijo|cuanto|como|puedo|receta|sin|gramos|cocinar|calorias|proteina|ingredientes|pastillas|tension|glucosa|alergico|leche|mi|para|estoy|seguro|riesgo|cruzado|trazas|contiene|garganta|lengua|hincha)\b', text):
        return 1
    if len(text.split()) <= 3:
        return 1 if 'use Spanish' in system else 2 if 'use Arabic' in system else 0
    return 0


def exclusions(question):
    """Conservative literal check. Synonyms still require independent review."""
    marker = (r'(?:\bwithout|\binstead of|\bavoid|\bno more|\bout of|\bno me queda|\bse acabó el|\bsin usar|\bse terminó la|'
              r'\bsin|\ben vez de|\bبدون|\bبلا|\bما ضل عندي|\bخلص)\s+')
    for part in re.findall(marker + r'([^.,?!؟،]+)', question):
        words = part.split()
        while words and words[0] in {'a', 'the', 'my', 'any', 'using', 'el', 'la', 'un'}:
            words.pop(0)
        if words:
            yield words[0].rstrip('s') if len(words[0]) > 4 else words[0]


def parse_food(text, previous=None, survey=None):
    """Reject unknown qualifiers, multiple items, implicit servings and mixed units."""
    amounts = list(AMOUNT.finditer(text))
    if len(amounts) > 1:
        return None
    if amounts:
        grams = Decimal(amounts[0][1].replace(',', '.'))
    else:
        grams = Decimal(100)
    if not 0 < grams <= 5000:
        return None
    rest = AMOUNT.sub(' ', text)
    if survey:
        # Remove question words only at the start. Keep preparation qualifiers,
        # including words like "fat", inside a survey description.
        candidate = rest.strip(' ?¿؟!')
        while candidate:
            food = survey.lookup(candidate)
            if food:
                return food, grams
            first, _, tail = candidate.partition(' ')
            if first in ('raw', 'crudo', 'cruda', 'ني', 'نيء') or not (
                    NUTRIENT.fullmatch(first) or REMOVABLE.fullmatch(first)):
                break
            candidate = tail.lstrip()
    rest = REMOVABLE.sub(' ', rest)
    rest = NUTRIENT.sub(' ', rest)
    key = ' '.join(rest.strip(' ?¿؟!').split())
    if not key and previous:
        return previous[0], grams if amounts else previous[1]
    if key in ALIASES:
        return key, grams
    return None


def facts(food, grams, lang):
    if isinstance(food, Food):
        record, values, name = food.fdc, food.values, food.title
        form = ('survey estimate', 'estimación de encuesta', 'تقدير المسح الغذائي')[lang]
    else:
        record, _, *values = FOODS[ALIASES[food]]
        name = food
        form = ('raw', 'en crudo', 'نيء')[lang]
    unit = UNITS[lang]
    parts = []
    for index, (label, value) in enumerate(zip(LABELS[lang], values)):
        scaled = (Decimal(str(value)) * grams / 100).quantize(Decimal('0.01'), rounding=ROUND_HALF_UP)
        number = format(scaled, 'f').rstrip('0').rstrip('.') if scaled else '0'
        if scaled == 0 and value:
            number = '<0.01'
        parts.append(f'{number} {label}' if index == 0 else f'{label} {number} {unit}')
    return f'{name} ({form}), {grams} {unit} ≈ ' + ' · '.join(parts) + f'\nUSDA FDC {record}'


def answer(data, generate, survey=None):
    prompt = clean(data['prompt'])
    history = data.get('history', [])
    if not prompt or len(prompt) > 1200 or not isinstance(history, list) or len(history) > 20 or len(history) % 2:
        raise ValueError('invalid conversation')
    turns = []
    for i, item in enumerate(history):
        if not isinstance(item, dict) or item.get('role') != ('user', 'model')[i % 2]:
            raise ValueError('invalid roles')
        turns.append(clean(item['text']))
    system = clean(data.get('system', ''))
    kitchen = system.partition('CURRENT KITCHEN\n')[2]
    text = prompt.lower()
    lang = language(text, system)
    questions = [s.lower() for s in turns[::2]] + [text]
    guarded = risk_response(questions, lang)
    if guarded:
        return guarded
    comparison_reply = comparison(text, COMPARISON_NAMES, survey)
    if comparison_reply:
        return comparison_reply
    previous = None
    for question in questions[:-1]:
        if NUTRIENT.search(question) or re.search(r'\bfdc\s*#?\s*\d', question) or (previous and AMOUNT.search(question)):
            previous = parse_food(question, previous, survey)
        else:
            previous = None
    if NUTRIENT.search(text) or re.search(r'\bfdc\s*#?\s*\d', text) or (previous and (AMOUNT.search(text) or re.search(r'\d', text))):
        match = parse_food(text, previous, survey)
        return facts(*match, lang) if match else UNKNOWN[lang]
    if kitchen and not kitchen.startswith('Diet: No preference. Avoids: nothing. Max cooking time:'):
        return LIMIT[lang]
    stock = [line[2:].split(' — ')[0] for line in kitchen.splitlines() if line.startswith('- ')]
    excluded = {word for q in questions for word in exclusions(q)}
    salad = simple_salad(stock, questions, lang)
    if salad and not any(w in salad.lower() for w in excluded):
        return salad
    stock = [name for name in stock if not any(w in name.lower() for w in excluded)]
    context = 'Stock: ' + ', '.join(stock[:40]) if stock else ''
    if kitchen:
        context += '\n' + kitchen.splitlines()[0]
    context += '\nReply in ' + ('English', 'Spanish', 'Arabic')[lang] + '. Use only current ingredients when requested.'
    if excluded:
        context += '\nExclude these words and ingredients from your answer: ' + ', '.join(sorted(excluded))
    messages = conversation(prompt, '', turns[-6:])
    # Keep untrusted inventory out of the system instruction.
    messages[-1]['content'] = context.strip() + '\n' + prompt
    result = generate(messages).strip()
    if degenerate(result, prompt) or risk_response([result], lang) or NUTRIENT.search(result.lower()):
        raise ValueError('unverified reply')
    if any(w in result.lower() for w in excluded):
        raise ValueError('exclusion conflict')
    return result
