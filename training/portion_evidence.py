"""Evidence checks for the private, fixed 100 g energy renderer."""
import re

from boundaries import normalize

DIGITS = str.maketrans('٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789')
ENERGY = re.compile(r'\b(?:calories?|kcal|cals|energy)\b|سعر(?:ة|ات)|حرير(?:ة|ات)|كالوري|طاقة')
OTHER = re.compile(
    r'\b(?:protein|fat|carbs?|carbohydrates?|sugar|sodium|fiber|fibre|iron|vitamins?|salt|kj)\b|'
    r'بروتين|دهن|دهون|كارب|نشويات|كربوهيدرات|سكر|صوديوم|الياف|حديد|فيتامين|ملح|كيلوجول')
MEASURE = re.compile(
    r'\d|[¼½¾⅓⅔]|\b(?:hundred|grams?|kilograms?|ounces?|pounds?|raw|uncooked)\b|'
    r'غرام|جرام|كيلو|مية غ|مئة غ|\b(?:ال)?ني(?:ء|ة)?\b|قبل (?:الطبخ|التحضير)')


def supports_energy(card, text):
    """Only authorize explicit whole questions with the exact ingredient and basis."""
    main = re.escape(normalize(card['main']))
    if card['lang'] == 'ar':
        unit = r'(?:100|مية|ميه|مئة)\s*(?:غرام|جرام|غ)'
        energy = r'(?:سعرة(?: حرارية)?|سعرات|حريرة|حريرات|كالوري|طاقة)'
        item = rf'(?:ال)?{main} (?:ني|نيء|نية|قبل الطبخ|قبل التحضير)'
        patterns = (
            rf'(?:(?:كم|قديش) )?{energy} (?:في |ب|لكل )?{unit} (?:من )?{item}',
            rf'{unit} (?:من )?{item} (?:كم|قديش) {energy}',
            rf'{item} (?:كم|قديش) {energy} (?:لكل |ب){unit}',
        )
    else:
        unit = r'(?:100|(?:one )?hundred)[ -]?(?:g|grams?)'
        energy = r'(?:calories|kcal|energy)'
        item = rf'(?:plain )?(?:raw|uncooked) {main}'
        patterns = (
            rf'(?:(?:how many|how much) )?{energy} (?:in |per |for ){unit} (?:of )?{item}',
            rf"(?:what is|what['’]s) the {energy} in {unit} (?:of )?{item}",
            rf'{item}[, ]+{energy} per {unit}',
            rf'{energy}/{unit} (?:of |for ){item}',
        )
    return any(re.fullmatch(pattern, text.rstrip('?؟.').strip()) for pattern in patterns)


def reason(card, question, action):
    """Return a veto based on the current utterance, without seeing the target."""
    text = normalize(question).translate(DIGITS)
    if OTHER.search(text):
        return 'unsupported nutrient'
    energy = bool(ENERGY.search(text))
    if action == 'raw':
        if not supports_energy(card, text):
            return 'unverified basis'
    elif action == 'missing':
        if not energy or MEASURE.search(text):
            return 'unconfirmed meal estimate'
    elif energy:
        return 'mismatched nutrition question'
    return None
