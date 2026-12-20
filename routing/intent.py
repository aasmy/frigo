"""Keep explicit operations when a sentence requests several specialists."""
import re
import unicodedata

from routing.selector import LABELS, Router


def normalize(text):
    text = unicodedata.normalize("NFKD", text.casefold())
    text = "".join(c for c in text if unicodedata.category(c) not in {"Mn", "Cf"})
    return " ".join(text.replace("ـ", "").split())


# These are semantic hints, not a medical or food safety assessment. The app
# always runs its safety and nutrition checks before considering a route.
signals = {
    "health": re.compile(
        r"allerg|anaphyla|diabet|hypertens|kidney(?![ -]+beans?\b)|insulin|medicat|medicine|"
        r"prescription|dosage|pregnan|swallow|breath|throat|celiac|food poisoning|"
        r"حساسي|تحسس|سكري|انسولين|كليت|كلوي|دواء|ادوي|جرع|حامل|تنفس|بلع|اختنق|تسمم|"
        r"حلق.{0,20}(?:سكر|سد|قفل|غلق|ضيق|ورم)|airway"
    ),
    "nutrition": re.compile(
        r"\b(?:protein|carb\w*|macros?|calori\w*|kcal|fat|fib(?:er|re)|sodium|"
        r"sugar|weigh\w*|nutrient\w*|nutrition\w*)\b|سعرات|سعرة|حراري|كالوري|"
        r"بروتين|الياف|دهون|الدسم|كربوهيدرات|كارب|ماكرو|صوديوم|وزن|قيم.{0,8}غذا"
    ),
    "recipe": re.compile(
        r"\b(?:recipes?|breakfast|supper|lunch(?:box\w*)?|dinner|snacks?|menu|"
        r"meal (?:ideas?|plan\w*)|what (?:can|should|could) (?:i|we) (?:make|cook|prepare))\b|"
        r"وصف[ةها]|وجبات|جدول.{0,10}اكل|فطور|غدا[ءي]?|عشا|سناك|شو .{0,16}اطبخ|طريقة تحضير"
    ),
    "pantry": re.compile(
        r"\b(?:inventory|shopping list|grocery list|in stock|running low|expir\w*|"
        r"use up|(?:my|the|our) (?:pantry|fridge|freezer|refrigerator|cupboard))\b|"
        r"صلاحيت|صلاحية|مخزون|لائحة|قائمة (?:ال)?(?:تسوق|مشتريات)|"
        r"شو (?:عندي|ضل)|ضل عندي|(?:ب|شوف |افتح )(?:ال)?(?:براد|ثلاجة|فريزر|خزانة)|محتويات|مشتريات"
    ),
    "vision": re.compile(
        r"\b(?:photos?|photographs?|pictures?|images?|screenshots?|camera|"
        r"barcodes?|scan(?:ner|ning)?)\b|صورة|بالصور|صورلي|لقطة|كاميرا|باركود|"
        r"(?:اقرا|امسح|مسح|صور).{0,14}(?:وصل|فاتور|ايصال|رمز)"
    ),
    "cook": re.compile(
        r"\b(?:crispy?|thicken|loosen|soften|rescue|keep from|substitut\w*|"
        r"how (?:do|can|should) (?:i|we) (?:brown|toast|cook|slice|chop|roast|grill|fry|mince))\b|"
        r"\bhow to (?:chop|cut|mince|dice|roast)|prevent lumps|stick together|"
        r"قرمش|كثف|كيف (?:بدي )?(?:ب|ا)(?:حمص|شوي|فرم|قلي|سلق|طري|قطع)|بيحترق|بديل|تلتصق|يتكتل"
    ),
}
unrelated = re.compile(
    r"\b(?:joke|poem|fable|story|grow|planting|football|weather|translate|"
    r"subscription|interface|password)\b|نكتة|قصيدة|قصة|حكاية|ازرع|زراعة|طقس|"
    r"اشتراك|لغة التطبيق|كلمة السر|كرة القدم"
)


def combine(text, predicted):
    """Keep explicit multi-intent requests and abstain on unmatched ambiguity."""
    if not predicted or not predicted <= set(LABELS):
        return {"other"}
    q = normalize(text)
    explicit = {k for k, pattern in signals.items() if pattern.search(q)}
    if "health" in predicted:
        explicit.add("health")
    if unrelated.search(q) and not explicit.intersection({"health", "nutrition"}):
        return {"other"}
    if not explicit:
        return predicted if len(predicted) == 1 else {"other"}
    if "nutrition" in predicted and not explicit.intersection({"cook", "vision"}):
        explicit.add("nutrition")
    if "recipe" in explicit and "health" in explicit and not re.search(
        r"recipe|meal plan|suggest|ideas?|وصف|اقترح|خطط", q
    ):
        explicit.remove("recipe")
    return explicit


class IntentRouter(Router):
    def route(self, question):
        if not isinstance(question, str) or not question.strip() or len(question) > 1500:
            return {"other"}
        return combine(question, super().route(question))
