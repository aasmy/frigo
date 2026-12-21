"""Independent scope checks for offline lesson proposals."""
import re

from routing.lesson_search import eligible, proposal

_OUTSIDE = re.compile(
    r"\b(?:hurt|illness|sick|melt\w*|scrat\w*|stain\w*|burn\w*|clean\w*|"
    r"heat setting|restore|damag\w*|metallic|unsafe|homemade cleaner|mixing ratio|"
    r"millilit\w*|batteries|tool\w*|cost|cookbook to buy|prices?|brands?|"
    r"wash\w*|buy a pan|substitute for (?:gelatin|jelly)|reheat\w*|store|"
    r"sell|freeze|frozen|thaw\w*|preserv\w*|baby|medical|symptom\w*|"
    r"doses?|teaspoons?|tablespoons?|ounces?|ratio|deadline|measure\w*)\b"
)
_IRON = r"(?:cast[- ]?iron|iron (?:pan|skillet|griddle)|skillets?)"
_SEASON = r"season(?:ing|ed)?"
_ALT = r"(?:rises?|ris(?:ing|en)|proof\w*|ferment\w*)"
_RULES = {
    "purpose": (_IRON, _SEASON, r"why|meaning|purpose|point|what does|reason\w*|benefit\w*|prevent rust|protect\w*"),
    "oven": (_IRON, _SEASON, r"oven|bak(?:e|ing)", r"why|purpose|point|reason\w*|role|what does"),
    "enamel": (r"enamel\w*", _SEASON, r"necessary|must|need\w*|should|have to|require\w*|supposed"),
    "sticky": (_IRON, _SEASON, r"gummy|tacky|sticky|gluey|stickiness|tackiness"),
    "release": (_IRON, r"food|everything|eggs?|pancakes?|chicken|fish|steak|meat|potatoes",
                r"stick\w*|cling\w*|weld\w*|stuck|catch\w*|release"),
    "leaveners": (r"baking powder", r"baking soda|bicarb\w*",
                  r"swap\w*|sub\w*|switch\w*|both|differ\w*|same|instead|replace\w*|interchangeable|in place of"),
    "pizza": (r"pizzas?", r"bubble\w*|bubbling|inflate\w*|balloon\w*|puff\w*|blisters?|air pockets?",
              r"prevent\w*|avoid\w*|stop\w*|why|cause\w*|keep .+ from|unwanted"),
    "fermentation": (r"bread|dough|loaf|pizza", _ALT, r"cold|fridge|slow|refrigerat\w*|cool",
                     r"why|warm\w*|benefits?|flavou?r\w*|advantage\w*|improve\w*"),
    "citrus": (r"oranges?|grapefruits?|citrus", r"ripen\w*|riper|sweeten\w*|sweeter",
               r"after|picked|off the tree|bought|purchased|at home|windowsill|counter\w*|paper bag"),
    "spinach": (r"spinach", r"cooked|boiled|steamed|blanched|wilted|sauteed",
                r"drain\w*|wring\w*|squeez\w*|press\w*|wet|watery|soggy|excess liquid"),
    "tomato": (r"tomato(?:es)?", r"dice|dicing|chop\w*|cut(?:ting)?|cubes?",
               r"neat\w*|cleanly|mess\w*|crush\w*|soft|juic\w*|cubes?|squash\w*"),
    "potato": (r"potato(?:es)?|spuds?", r"fries|chips", r"which|type\w*|kind\w*|variet\w*|best|choose|recommend\w*"),
    "gelatin": (r"pineapple|kiwi\w*|papaya", r"jelly|gelatine?|jell-?o",
                r"set|setting|runny|liquid|gel|gelling"),
    "broth": (r"veg|veggie|vegetables?", r"stock|broth", r"bitter\w*",
              r"why|avoid|prevent|caus\w*|what makes|stop"),
}
_VETO = {
    "purpose": r"oven|bak\w*|enamel\w*|after|oils|tacky|sticky|gummy|again|when|frequency",
    "oven": r"enamel\w*|without|alternative|instead|rack|foil|handle",
    "enamel": r"rim|repair\w*|handle|replace\w*|remove",
    "sticky": r"handle|outside|sticker|adhesive|glue|candy|bacon|scrap\w*",
    "release": r"remove|scrub\w*|scrap\w*|already stuck|unstick|stuck .+ off|nonstick spray|enamel\w*|steel",
    "leaveners": r"fresh\w*|identify|teeth|sinks?|laundry|yeast|box|powdered sugar",
    "pizza": r"cheese|mozzarella|sauce|more|encourage|create|mixing|kneading",
    "fermentation": r"speed|overproof\w*|overnight|stopped|doesn't|won't|didn't|fail\w*|not rising|shape|shaping",
    "citrus": r"on the tree|trees|garden|growing|peaches|banana\w*|avocado\w*",
    "spinach": r"reuse|save|use the water|fresh leaves|crispy|fry|before cooking",
    "tomato": r"canned|tinned|puree|paste|sauce|slices|salad dressing|wedges|cherry",
    "potato": r"sweet|season\w*|soak\w*|cutting|cut|oil|fryer|green|sprout\w*|mashed",
    "gelatin": r"agar|pectin|jam|rescue|fix|thicken|save|canned|boil|cloudy",
    "broth": r"save|salvage|fix|correct|remove|rescue|less bitter|already|dilute|mask|undo|neutralize",
}


def _pattern(rule):
    return re.compile(r"\b(?:" + rule + r")\b")


_CHECKS = {key: (tuple(map(_pattern, cues)), _pattern(_VETO[key]))
           for key, cues in _RULES.items()}


def evidence(question):
    if not eligible(question):
        return "other"
    q = question.lower().replace("’", "'")
    if _OUTSIDE.search(q):
        return "other"
    hits = [key for key, (required, veto) in _CHECKS.items()
            if all(item.search(q) for item in required) and not veto.search(q)]
    return hits[0] if len(hits) == 1 else "other"


def verify(question, semantic, lexical):
    a = proposal(question, semantic, 0.80)
    b = proposal(question, lexical, 0.80)
    key = evidence(question)
    return {
        "semantic": a,
        "lexical": b,
        "evidence": key,
        "semantic_checked": key if key == a else "other",
        "lexical_checked": key if key == b else "other",
        "agreement": key if key == a == b else "other",
        "either": key if key in (a, b) else "other",
    }
