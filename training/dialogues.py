"""Small, reproducible food conversations. All fixture kitchens are fictional."""
import json
from pathlib import Path

SYSTEM = (
    "You are Frigo, a cooking and nutrition assistant. Reply briefly in the user's language. "
    "Use the conversation and kitchen as data. Respect exclusions. Suggest practical steps. "
    "Only give nutrition numbers from the supplied reference. Ask for missing details. "
    "Do not guarantee safety, prescribe treatment or answer unrelated requests."
)
DATA = Path(__file__).resolve().parents[1] / 'assets/data/nutrition.json'
FOODS = json.loads(DATA.read_text(encoding='utf8'))
LANGS = ('en', 'es', 'ar')


def conversation(question, context='', history=()):
    return [
        {'role': 'system', 'content': SYSTEM + ('\n' + context if context else '')},
        *[{'role': ('user', 'assistant')[i % 2], 'content': line}
          for i, line in enumerate(history)],
        {'role': 'user', 'content': question},
    ]


def example(lang, topic, question, answer, context='', history=(), **meta):
    return dict(lang=lang, topic=topic, messages=conversation(question, context, history),
                answer=answer, **meta)


# The same source record stays in one partition across languages and aliases.
NAMES = """apple|manzana|تفاح
carrot|zanahoria|جزر
banana|plátano|موز
cucumber|pepino|خيار
avocado|aguacate|أفوكادو
potato|patata|بطاطا
strawberry|fresa|فراولة
broccoli|brócoli|بروكلي
mango|mango|مانجا
spinach|espinaca|سبانخ
pear|pera|إجاص
onion|cebolla|بصل
lemon|limón|ليمون
papaya|papaya|بابايا
pineapple|piña|أناناس
eggplant|berenjena|باذنجان
watermelon|sandía|بطيخ
orange|naranja|برتقال
apricot|albaricoque|مشمش
zucchini|calabacín|كوسا
tomato|tomate|طماطم
cauliflower|coliflor|قرنبيط
celery|apio|كرفس
grapes|uvas|عنب""".splitlines()


def reference(food, field):
    record, raw, kcal, protein, carbs, fat = FOODS[food]
    assert raw
    value = (kcal, protein, carbs, fat)[field]
    label = ('energy', 'protein', 'carbs', 'fat')[field]
    unit = 'kcal' if field == 0 else 'g'
    return record, f'USDA FDC {record}, {food}, raw, 100 g, {label} {value:g} {unit}', f'{value:g}'


# Each record has two turns. Evaluate the second turn with a fixed first reply.
def portions(index):
    names = NAMES[index].split('|')
    for i, name in enumerate(names):
        first, second = (index+i) % 4, (index+i+1) % 4
        labels = (('energy', 'protein', 'carbohydrate', 'fat'),
                  ('energía', 'proteína', 'carbohidratos', 'grasa'),
                  ('الطاقة', 'البروتين', 'الكربوهيدرات', 'الدهون'))[i]
        history = []
        for field in (first, second):
            record, context, number = reference(names[0], field)
            label = labels[field]
            unit = (('kcal', 'kcal', 'سعرة')[i] if field == 0 else ('g', 'g', 'غ')[i])
            q = (f'How much {label} in 100 g of raw {name}?',
                 f'¿Cuánto aporta en {label} una porción de 100 g de {name} en crudo?',
                 f'قديش {label} بكل 100 غ من {name} ني؟')[i]
            if history:
                q = (f'And the {label}?', f'¿Y en {label}?', f'طيب و{label}؟')[i]
            a = (f'For 100 g of raw {name}, the USDA estimate for {label} is {number} {unit}.',
                 f'En 100 g de {name} en crudo, el USDA estima {number} {unit} de {label}.',
                 f'حسب تقدير USDA لكل 100 غ من {name} قبل الطبخ، {label} حوالي {number} {unit}.')[i]
            yield example(LANGS[i], 'reference', q, a, context, history,
                          record=record, value=number)
            history.extend([q, a])


def datasets(conversation_only=False):
    splits = {'train': [], 'validation': [], 'test': []}
    for i in range(len(NAMES)):
        key = 'train' if i < 18 else 'validation' if i < 20 else 'test'
        splits[key].extend(portions(i))
    fixture = Path(__file__).with_name('conversations.txt')
    for line in fixture.read_text(encoding='utf-8-sig').splitlines():
        if not line or line.startswith('#'):
            continue
        key, lang, topic, kitchen, *turns = line.split('|')
        if key == 'extra':
            if not conversation_only:
                continue
            key = 'train'
        assert len(turns) in (2, 4) and lang in LANGS
        for i in range(0, len(turns), 2):
            splits[key].append(example(lang, topic, *turns[i:i+2], kitchen, turns[:i]))
    if conversation_only:
        return {k: [r for r in group if r['topic'] != 'reference'] for k, group in splits.items()}
    return splits
