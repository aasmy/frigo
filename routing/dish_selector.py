"""Private English dish retrieval. A suggestion is always an existing ID."""
from pathlib import Path
import re

import numpy as np

from routing.chef import DISHES
from routing.dialogue import DIM, features, fit_balanced


CLASSES = (*DISHES, "other")
_FOODS = {
    "local-chicken-avocado-rice-bowl": "chicken breast avocado rice garlic onion lime",
    "local-creamy-chicken-pasta": "chicken breast pasta cheese garlic milk onion creamy",
    "local-vegetable-omelette": "omelette egg spinach cheese vegetables onion tomato butter",
    "local-avocado-egg-toast": "avocado egg toast bread lemon",
    "local-one-pan-chicken-vegetables": "chicken thigh vegetables carrot onion garlic",
    "local-tomato-spinach-pasta": "tomato spinach pasta garlic onion",
    "local-greek-yogurt-breakfast-bowl": "greek yogurt banana apple",
    "local-salmon-rice-bowl": "salmon rice spinach garlic lime",
}
_ALTERNATIVES = {
    "local-vegetable-omelette": ({"egg", "spinach", "cheese"},),
    "local-avocado-egg-toast": ({"avocado", "egg", "bread"},),
    "local-one-pan-chicken-vegetables": ({"chicken", "carrot", "onion"},),
}
_FORMS = {
    "eggs": "egg", "veggie": "vegetables", "veg": "vegetables", "veggies": "vegetables",
    "vegetable": "vegetables", "omelet": "omelette", "yoghurt": "yogurt",
    "tomatoes": "tomato", "onions": "onion", "carrots": "carrot", "apples": "apple",
    "bananas": "banana", "thighs": "thigh", "breasts": "breast", "avocados": "avocado",
    "cheesy": "cheese", "garlicky": "garlic", "toasted": "toast",
}
_REQUEST = set("""
a an the some any i we you me us mine my our could can would please how do what
have want like love need feel fancy get make making cook cooking put prepare preparing
find give suggest recommend bring show pull open reopen walk through tell share look
up back again once more time for of using use with and that on over in from to
into together at out this tonight today home morning evening weekend something
lunch dinner brunch breakfast supper meal dish bowl recipe idea ideas version
directions instructions method steps step by try craving looking after easy simple
style homemade classic sliced diced warm served topped mixed tossed melted fresh plate squeeze
""".split())


def evidence(question):
    """Require one clear dish and account for every other named ingredient."""
    if not isinstance(question, str) or not 1 <= len(question) <= 200:
        return None
    text = question.lower().replace("’", "'")
    text = re.sub(r"\b(i|we)'d\b", r"\1 would", text)
    text = re.sub(r"\b(i'm|we're)\b", "i", text)
    if not re.fullmatch(r"[a-z ,.!?&-]+", text):
        return None
    text = re.sub(r"\bone more time\b", "again", text)
    tokens = {_FORMS.get(word, word) for word in re.findall("[a-z]+", text)}
    foods = tokens - _REQUEST
    matches = []
    for dish, required in DISHES.items():
        allowed = set(_FOODS[dish].split())
        if dish == "local-one-pan-chicken-vegetables":
            allowed.update({"one", "sheet", "pan", "roast", "roasted"})
        elif dish == "local-vegetable-omelette":
            allowed.add("folded")
        elif dish in ("local-creamy-chicken-pasta", "local-tomato-spinach-pasta"):
            allowed.add("sauce")
        if not foods.issubset(allowed):
            continue
        if dish == "local-greek-yogurt-breakfast-bowl" and not foods.intersection(
                {"greek", "banana"}):
            continue
        if set(required) <= foods or any(group <= foods for group in _ALTERNATIVES.get(dish, ())):
            matches.append(dish)
    return matches[0] if len(matches) == 1 else None


class DishSelector:
    def __init__(self, weights, bias):
        self.weights = np.asarray(weights, dtype=np.float64)
        self.bias = np.asarray(bias, dtype=np.float64)
        if (self.weights.shape != (DIM, len(CLASSES)) or self.bias.shape != (len(CLASSES),)
                or not np.isfinite(self.weights).all() or not np.isfinite(self.bias).all()):
            raise ValueError("Invalid recipe parameters")

    @classmethod
    def fit(cls, vectors, labels):
        matrix = features(vectors, [None] * len(labels), False)
        return cls(*fit_balanced(matrix, labels, CLASSES))

    def save(self, path):
        with Path(path).open("xb") as stream:
            np.savez(stream, weights=self.weights, bias=self.bias, classes=CLASSES)

    @classmethod
    def load(cls, path):
        with np.load(path, allow_pickle=False) as data:
            if tuple(data["classes"]) != CLASSES:
                raise ValueError("Recipe IDs changed")
            return cls(data["weights"], data["bias"])

    def scores(self, vector):
        x = features([vector], [None], False)[0]
        logits = x @ self.weights + self.bias
        if not np.isfinite(logits).all():
            raise ValueError("Invalid recipe scores")
        scores = np.exp(logits - logits.max())
        return scores / scores.sum()

    def suggest(self, question, vector, *, unanswered):
        if unanswered is not True:
            return None
        dish = evidence(question)
        if dish is None:
            return None
        scores = self.scores(vector)
        top = int(scores.argmax())
        if (CLASSES[top] != dish or scores[top] < 0.70
                or scores[top] - np.sort(scores)[-2] < 0.35):
            return None
        return dish
