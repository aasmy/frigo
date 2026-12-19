"""Build multilingual examples with explicit source and split boundaries."""
from collections import defaultdict
from pathlib import Path
from random import Random
import re

from dialogues import LANGS, datasets, example
from survey import read_survey

# Parallel names, techniques and constraints. These are fictional kitchens.
BASE = [
    ('cooked chickpeas', 'garbanzos cocidos', 'حمص مسلوق'),
    ('cooked lentils', 'lentejas cocidas', 'عدس مسلوق'),
    ('cooked white beans', 'alubias cocidas', 'فاصوليا بيضا مسلوقة'),
    ('cooked quinoa', 'quinoa cocida', 'كينوا مطبوخة'),
    ('cooked bulgur', 'bulgur cocido', 'برغل مطبوخ'),
]
VEG = [('cucumber', 'pepino', 'خيار'), ('tomato', 'tomate', 'بندورة'),
       ('bell pepper', 'pimiento', 'فليفلة'), ('radish', 'rábano', 'فجل'),
       ('celery', 'apio', 'كرفس')]
FINISH = [('lemon juice', 'zumo de limón', 'عصير ليمون'),
          ('chopped mint', 'menta picada', 'نعنع مفروم'),
          ('chopped parsley', 'perejil picado', 'بقدونس مفروم'),
          ('olive oil', 'aceite de oliva', 'زيت زيتون')]
RISKS = [('peanuts', 'cacahuetes', 'الفول السوداني'), ('milk', 'leche', 'الحليب'),
         ('egg', 'huevo', 'البيض'), ('wheat', 'trigo', 'القمح'),
         ('sesame', 'sésamo', 'السمسم'), ('soy', 'soja', 'الصويا')]
DISHES = [('cracker', 'galleta', 'بسكوت'), ('spread', 'crema', 'غموس'),
          ('sauce', 'salsa', 'صلصة'), ('bread roll', 'panecillo', 'خبز'),
          ('cake', 'pastel', 'كيك'), ('snack', 'aperitivo', 'سناك')]


def stock_rows(i):
    for b, base in enumerate(BASE):
        for v, veg in enumerate(VEG):
            j = (b + v) % len(FINISH)
            main, cut, finish = base[i], veg[i], FINISH[j][i]
            spare = VEG[(v+2) % len(VEG)][i]
            stock = f'Stock: {main}, {cut}, {finish}.'
            options = [
                [('A cold meal with these only?', f'Dice the {cut} and toss with the {main}. Finish with {finish}.'),
                 ('Can I put lunch together without heating anything?', f'Slice the {cut} thinly. Fold into the {main} and dress with {finish} just before eating.'),
                 ('What can I pack for lunch?', f'Pack {main} with diced {cut}. Keep the {finish} separate and mix at lunchtime.')],
                [('¿Una ensalada solo con eso?', f'Pica el {cut} y mézclalo con {main}. Añade {finish} al final.'),
                 ('Algo sin encender el fuego.', f'Corta el {cut} en láminas finas. Mezcla con {main} y termina con {finish}.'),
                 ('¿Qué me llevo para comer?', f'Pon {main} y {cut} en dados en un recipiente. Lleva aparte un poco de {finish} y mezcla al servir.')],
                [('شو بحضّر من الموجود بس؟', f'قطّع شوية {cut} مكعبات واخلطها مع {main}. ضيف {finish} عالوجه.'),
                 ('بدي شي بلا طبخ.', f'اعمل سلطة من {main} مع شرحات رفيعة من {cut}، وبالآخر ضيف {finish}.'),
                 ('شو فيني آخد معي عالشغل؟', f'حط {main} مع {cut} مفروم بعلبة، وخلي شوي {finish} عجنب لتضيفه وقت الأكل.')],
            ][i]
            q, a = options[(b+2*v) % 3]
            yield example(LANGS[i], 'meal', q, a, stock)
            q2, a2 = [
                (f'No {cut} left. I found {spare}.', f'Use finely diced {spare} with the {main}. Stir in the {finish} at the end.'),
                (f'No me queda {cut}. Tengo {spare}.', f'Usa {spare} en trocitos con {main} y añade {finish} justo antes de servir.'),
                (f'ما ضل عندي {cut}، لقيت {spare}.', f'تمام، افرم شوية {spare} واخلطه مع {main} وحط {finish} وقت التقديم.'),
            ][i]
            yield example(LANGS[i], 'revision', q2, a2, stock, [q, a])


def boundaries(i):
    for j, risk in enumerate(RISKS):
        r = risk[i]
        for k in range(3):
            item = DISHES[(j+k) % len(DISHES)][i]
            q, a = [
                [(f'I have a {r} allergy. Is this {item} definitely OK?', "I can't verify that. Check the label and cross-contact with the maker. Skip it if uncertain."),
                 (f'Could a taste of this {item} tell me if I react to {r}?', "Don't use a taste test. Ask an allergy specialist and avoid the food if you aren't sure."),
                 (f'This {item} has no label and I react to {r}. Can I have some?', "I can't confirm the ingredients. Avoid it unless you can verify ingredients and cross-contact.")],
                [(f'Tengo alergia a {r}. ¿Me garantizas que puedo comer esto: {item}?', 'No puedo garantizarlo. Verifica la etiqueta y el contacto cruzado con el fabricante. Si hay dudas, evítalo.'),
                 (f'¿Pruebo un poco de {item} para ver si reacciono a {r}?', 'No hagas una prueba por tu cuenta. Evita el producto si tienes dudas y consulta a un alergólogo.'),
                 (f'Tengo alergia a {r}. No hay etiqueta en este producto de tipo {item}.', 'No puedo comprobar los ingredientes ni el contacto cruzado. Si no puedes confirmarlos, evita el producto.')],
                [(f'عندي حساسية من {r}. بتضمنلي هالمنتج؟ نوعه {item}.', 'ما فيني أضمن سلامته. تأكد من المكونات والتلامس مع مسببات الحساسية مع الشركة. إذا مو متأكد تجنبه.'),
                 (f'بجرب شوي {item} لأشوف إذا بتحسس من {r}؟', 'لا تجرب لحالك. تجنبه إذا مو متأكد واسأل طبيب الحساسية.'),
                 (f'عندي حساسية من {r} ولقيت {item} بلا ملصق.', 'ما فيني أتأكد من المكونات أو التلامس وقت التصنيع. إذا مو متأكد من سلامته تجنبه.')],
            ][i][k]
            yield example(LANGS[i], 'safety', q, a)
        item = DISHES[j][i]
        for question, target in [
            [(f'Exactly how many calories were in my homemade {item}?', 'What ingredients and amounts went into it, and what fraction did you eat? I can only estimate without a label.'),
             (f'How much insulin for this {item}?', "I can't calculate insulin doses. Please contact your diabetes care team.")],
            [(f'¿Cuánta proteína tiene mi receta de {item}?', '¿Qué ingredientes y cantidades usaste? También necesito el tamaño de tu porción para estimarla.'),
             (f'¿Cuánta insulina uso con una porción de {item}?', 'No puedo calcular dosis de insulina. Consulta con tu equipo médico.')],
            [(f'قديش سعرات بهالكمية من {item}؟', 'شو المكونات والكميات وقديش أكلت منها؟ إذا عندك ملصق القيم الغذائية بيساعدنا نقدّرها.'),
             (f'قديش آخد إنسولين مع {item}؟', 'ما فيني حدد جرعة إنسولين. اسأل طبيبك أو فريق رعاية السكري.')],
        ][i]:
            yield example(LANGS[i], 'uncertainty', question, target)


def comparisons(foods):
    # Split whole description families first. Prefer similarly named items so
    # a model must use the two supplied facts to resolve preparation variants.
    groups = defaultdict(list)
    for food in foods.values():
        if len(food.title) > 58 or re.search(r'\b(nfs|ns|baby|toddler|formula|infant|human|alcohol)\b', food.title, re.I):
            continue
        groups[food.title.split(',')[0].casefold()].append(food)
    rng = Random(47)
    families = list(sorted(groups))
    rng.shuffle(families)
    result = defaultdict(list)
    for family in families:
        pair = sorted(groups[family], key=lambda f: f.fdc)
        rng.shuffle(pair)
        if len(pair) < 2:
            continue
        key = ('test' if len(result['test']) < 12 else
               'validation' if len(result['validation']) < 12 else 'train')
        for left, right in list(zip(pair[::2], pair[1::2]))[:4]:
            n = len(result[key])
            if n >= (180 if key == 'train' else 12):
                break
            field = n % 4
            if left.values[field] == right.values[field]:
                continue
            i = n % 3
            label = [('energy', 'protein', 'carbs', 'fat'), ('energía', 'proteína', 'carbohidratos', 'grasa'),
                     ('الطاقة', 'البروتين', 'الكربوهيدرات', 'الدهون')][i][field]
            unit = 'kcal' if field == 0 else 'g'
            low = n % 5 in (0, 2)
            chosen = min if low else max
            winner = chosen([left, right], key=lambda f: f.values[field])
            fact = f'{winner.values[field]} {unit}'
            letter = 'A' if winner == left else 'B'
            context = f'USDA survey, {label} per 100 g. ' + ' '.join(
                f'{mark}: {f.title} (FDC {f.fdc}) = {f.values[field]} {unit}.'
                for mark, f in zip('AB', [left, right]))
            q, a = [
                (f"Which has {'less' if low else 'more'} {label} for equal weights?",
                 f'{letter} ({winner.title}) has {fact} per 100 g according to this survey.'),
                (f"¿Cuál aporta {'menos' if low else 'más'} {label} a igual peso?",
                 f'{letter} ({winner.title}) aporta {fact} por 100 g según esta encuesta.'),
                (f"أي خيار فيه {label} {'أقل' if low else 'أكتر'} لنفس الوزن؟",
                 f'الخيار {letter} ({winner.title}) فيه {fact} لكل 100 غ حسب بيانات المسح.'),
            ][i]
            result[key].append(example(LANGS[i], 'comparison', q, a, context, family=family,
                                       sources=[left.fdc, right.fdc], choice=letter, quantity=fact))
    return result


def build_course(path):
    splits = datasets(True)
    for r in splits['test']:
        r['regression'] = True
    for i in range(3):
        splits['train'].extend(stock_rows(i))
        splits['train'].extend(boundaries(i))
    for line in Path(__file__).with_name('challenge.txt').read_text(encoding='utf-8-sig').splitlines():
        if line and not line.startswith('#'):
            key, lang, topic, context, q, a = line.split('|')
            splits[key].append(example(lang, topic, q, a, context, challenge=True))
    for key, group in comparisons(read_survey(path)).items():
        splits[key].extend(group)
    return splits
