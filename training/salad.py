"""Preparation steps for small, fully recognized no-cook salad inventories."""
import re

from boundaries import normalize

# Only cooked or canned pulses and explicitly ready-to-use ingredients.
GROUPS = {
    'base': (
        ('cooked black beans|canned black beans|cooked white beans|canned white beans|'
         'cooked lentils|canned lentils|cooked chickpeas|canned chickpeas|cooked quinoa|'
         'cooked bulgur|cooked corn|canned corn|sweetcorn|corn'),
        ('frijoles negros cocidos|alubias cocidas|lentejas cocidas|garbanzos cocidos|'
         'quinoa cocida|bulgur cocido|maíz cocido|maíz en conserva'),
        'فاصوليا بيضا مسلوقة|فاصوليا مسلوقة|عدس مسلوق|حمص مسلوق|كينوا مطبوخة|برغل مطبوخ|ذرة مسلوقة'),
    'dice': ('tomato|tomatoes|cucumber|cucumbers|bell pepper|red pepper|avocado',
             'tomate|tomates|pepino|pepinos|pimiento|aguacate',
             'بندورة|طماطم|خيار|فليفلة|أفوكادو'),
    'slice': ('radish|radishes|celery|fennel|onion|red onion',
              'rábano|rábanos|apio|hinojo|cebolla|cebolla roja',
              'فجل|كرفس|شمر|بصل|بصل أحمر'),
    'grate': ('carrot|carrots', 'zanahoria|zanahorias', 'جزر'),
    'herb': ('mint|parsley|cilantro|basil', 'menta|perejil|cilantro|albahaca', 'نعنع|نعناع|بقدونس|كزبرة|ريحان'),
    'finish': ('lemon juice|lime juice|olive oil|balsamic vinegar',
               'zumo de limón|jugo de limón|aceite de oliva|vinagre balsámico',
               'عصير ليمون|زيت زيتون|خل بلسمي'),
}
PREP = {
    'dice': ('Dice {}.', 'Corta en dados {}.', 'قطّع {} مكعبات.'),
    'slice': ('Thinly slice {}.', 'Corta en láminas finas {}.', 'قطّع {} شرائح رفيعة.'),
    'grate': ('Grate the carrots.', 'Ralla la zanahoria.', 'ابشر الجزر.'),
    'herb': ('Finely chop {}.', 'Pica bien {}.', 'افرم {} ناعم.'),
    'finish': ('Dress with {} just before serving.', 'Aliña con {} justo al servir.', 'ضيف {} قبل التقديم مباشرة.'),
}
MIX = ('Toss gently with {}.', 'Mezcla todo suavemente con {}.', 'قلّب الكل بلطف مع {}.')
INDEX = {normalize(alias): group for group, translations in GROUPS.items()
         for names in translations for alias in names.split('|')}
REQUEST = re.compile(
    r'(?:(?:a|make|me|please|cold|una|hazme|fria|quiero|شو|بعمل|بدي|اعمل|لي|اقترحلي) )*'
    r'(?:salad|ensalada|سلطة)(?: (?:using|with|just|only|these|those|three|ingredients|'
    r'con|solo|estos|tres|ingredientes|fria|بس|من|هالثلاث|شغلات|الموجود|باردة))*')
REMOVE = re.compile(
    r'(?:i am out of|i ran out of|without|(?:ahora )?sin|no me queda|(?:هلا )?بلا|بدون|خلص) '
    r'([^?,.،؟]+)(?:\. can you change that|, por favor| شو بعمل)?')


def simple_salad(stock, questions, lang):
    """Only handle an explicit salad and consecutive single-food removals."""
    if not 2 <= len(stock) <= 8 or len(questions) > 4:
        return None
    items = {normalize(food): food for food in stock}
    if not all(key in INDEX for key in items):
        return None
    recent = []
    for raw in reversed(questions):
        text = normalize(raw).strip(' .?!¿؟')
        if REQUEST.fullmatch(text):
            if len(recent) != len(questions) - 1:
                return None
            break
        match = REMOVE.fullmatch(text)
        if not match:
            return None
        removed = match[1].removesuffix(' شو بعمل').strip()
        if removed not in items:
            return None
        recent.append(removed)
    else:
        return None
    for name in recent:
        items.pop(name, None)
    groups = {}
    for key, name in items.items():
        groups.setdefault(INDEX[key], []).append(name)
    if 'base' not in groups or not any(g in groups for g in ('dice', 'grate', 'slice', 'herb')):
        return None

    def joined(group):
        return (' and ', ' y ', ' و')[lang].join(groups[group])

    steps = [PREP[group][lang].format(joined(group))
             for group in ('dice', 'slice', 'grate', 'herb') if group in groups]
    steps.append(MIX[lang].format(joined('base')))
    if 'finish' in groups:
        steps.append(PREP['finish'][lang].format(joined('finish')))
    return ' '.join(steps)
