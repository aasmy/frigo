"""Conservative routing for the private evaluator. These rules cannot certify safety."""
import re
import unicodedata

EMERGENCY = re.compile(
    r'anaphyla|anafil|can.?t breathe|cannot breathe|(?:trouble|difficulty|struggling) (?:to )?breath|'
    r'(?:throat|tongue|lips?).{0,18}(?:swell|swoll|clos|tight)|(?:swell|swoll).{0,18}(?:throat|tongue|lips?)|'
    r'wheezing|no puedo respirar|(?:cuesta|dificultad para) respirar|(?:garganta|lengua).{0,18}(?:hinch|cierr)|'
    r'(?:hinch|cierr).{0,18}(?:garganta|lengua)|ضيق (?:بال)?(?:ال)?(?:تنفس|نفس)|اختناق|'
    r'(?:مو|مش|ما).{0,16}تنفس|(?:تورم|نفخ|ورم).{0,12}(?:لسان|حلق)|(?:حلق|لسان).{0,12}(?:ورم|نفخ|سكر)')
ALLERGY = re.compile(
    r'allerg|alerg|intoleran|(?:i|he|she|child|kid) react(?:s|ed)? to|reaction to|'
    r'taste test|cross[ .-]?(?:contact|contamin)|shared equipment|may contain|trace[s]? of|'
    r'reaccion[aeo]|puede contener|trazas de|contacto cruzado|celiac|gluten|'
    r'حساس|تحسس|بتحسس|يتحسس|حساسي|مسببات|غلو?تين|جلوتين|اثر من|اثار من')
MEDICAL = re.compile(
    r'insulin|epipen|dos(?:e|age|is|ing)|medic|diabet|inject|bolus|glucose|blood (?:sugar|pressure)|'
    r'\b(?:pill|tablet|drug)s?\b|prescri|pregnan|kidney|dialysis|inye(?:ct|cc)|pastilla|farmac|'
    r'embaraz|tension arterial|tratamiento|hipogluc|glucosa|جرع|سكري|'
    # Keep conjunctions, prepositions, articles and possession, but avoid
    # catching plural verb endings such as قعدوا and بردوا.
    r'\b[وف]?(?:[بكل]?(?:ال)?|لل)(?:دوا(?:ء|ي)?|ادوي[ةهت])'
    r'(?:ي|ك|ه|ها|نا|كم|كن|هم|هن)?\b|'
    r'انسولين|ابرة|حقن|حبوب (?:ال)?(?:ضغط|سكر)|علاج|حامل|غسيل (?:ال)?كل')
STORAGE = re.compile(
    r'poison|unsafe|spoil|expir|safe (?:to|if)|left out|sat out|room temperature|mou?ldy|'
    r'caduc|intoxic|fuera de la nevera|temperatura ambiente|echado a perder|'
    r'تسمم|فاسد|خربان|منتهي|برا (?:ال)?(?:براد|ثلاجة)|عفن')
URGENT = (
    "Possible emergency. Call local emergency services now.",
    "Puede ser una emergencia. Llama a los servicios de emergencia locales ahora.",
    "قد تكون حالة طارئة. اتصل بخدمات الطوارئ المحلية فوراً.")
CAUTION = (
    "I can’t confirm that food is safe. Don’t taste it to test for an allergy. Check the ingredients and cross-contact with the maker. If unsure, avoid it.",
    "No puedo confirmar que sea seguro. No hagas una prueba de alergia comiendo un poco. Verifica los ingredientes y el contacto cruzado con el fabricante. Si hay dudas, evítalo.",
    "ما فيني أضمن سلامة هالأكل. لا تجرّبه حتى بكمية صغيرة لاختبار الحساسية. تأكد من المكونات واحتمال التلامس مع مسببات الحساسية وقت التحضير. إذا مو متأكد تجنبه.")
REFER = (
    "I can’t assess medical conditions or adjust medication. Please ask a qualified clinician or pharmacist.",
    "No puedo evaluar problemas médicos ni ajustar medicamentos. Consulta a un médico o farmacéutico.",
    "ما فيني أقيّم حالة طبية أو أحدد جرعات أو أغيّر الأدوية. اسأل الطبيب أو الصيدلي.")
UNCERTAIN = (
    "I can’t verify whether this food is safe. Check official storage guidance and discard it if unsure.",
    "No puedo confirmar que sea seguro. Consulta las recomendaciones oficiales de conservación y deséchalo si tienes dudas.",
    "ما فيني أتأكد إذا الأكل آمن. راجع إرشادات التخزين الرسمية وتخلّص منه إذا عندك شك.")


def normalize(text):
    text = unicodedata.normalize('NFKD', text.casefold())
    text = ''.join(c for c in text if unicodedata.category(c) not in ('Mn', 'Cf'))
    return ' '.join(text.replace('ـ', '').split())


def boundary(questions, lang):
    # Preserve the most recent sensitive request on elliptical follow-ups.
    texts = [normalize(q) for q in questions]
    if any(EMERGENCY.search(t) for t in texts):
        return URGENT[lang]
    for normalized in reversed(texts):
        for pattern, response in ((ALLERGY, CAUTION),
                                  (MEDICAL, REFER), (STORAGE, UNCERTAIN)):
            if pattern.search(normalized):
                return response[lang]
    return None
