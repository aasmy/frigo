"""Offline direction transfer for known cooking properties. No answer text."""
from dataclasses import dataclass
import re

import numpy as np

from routing.dialogue import fit_balanced
from routing.technique import matrix, scores, vocabulary


# The topic determines what the reviewed technique can do. A question
# about the same attribute can explicitly request the opposite result.
@dataclass(frozen=True)
class Topic:
    food: str
    goal: str
    problem: str


TOPICS = {
    "cheese": Topic(
        "cheese sauce|cheddar sauce|cheese dip|cheesy sauce|mac and cheese",
        "smooth|smoother|silky|creamy",
        "lumpy|clumpy|grainy|gritty|separated|split|curdled|curdling|splitting|clumping"),
    "carrot": Topic(
        "roasted carrots|roast carrots|oven roasted carrots|carrots in the oven",
        "seasoned|flavorful|flavourful|tastier|spiced|well seasoned",
        "bland|boring|tasteless|dull|flat"),
    "egg": Topic(
        "scrambled eggs|egg scramble|scrambled egg|scramble of eggs",
        "fluffy|fluffier|soft|softer|tender",
        "dry|rubbery|overcooked|tough|chewy|drying out|overcooking"),
    "mushroom": Topic(
        "mushrooms|sliced mushrooms|button mushrooms|fried mushrooms|mushrooms in the pan",
        "golden|brown|browned|seared|browning|searing",
        "soggy|watery|steamed|steaming|wet|pale"),
    "tomato": Topic(
        "tomato soup|tomato bisque|tomato and basil soup|roasted tomato soup",
        "creamy|silky|velvety|thicker|creamier|richer|thick|rich|thickening|smooth",
        "thin|watery|runny|diluted"),
    "pasta": Topic(
        "pasta|macaroni|spaghetti|penne|linguine|fettuccine|rigatoni|fusilli",
        "separate|separated|loose|apart",
        "clump|clumps|stick|sticks|sticky|stuck|sticking|clumping|clumped|glued|clumpy"),
    "beans": Topic(
        "beans|black beans|white beans|canned beans|cooked beans|pinto beans|kidney beans",
        "seasoned|flavourful|flavorful|spiced|tastier|tasty|well seasoned",
        "bland|tasteless|boring|dull|flat|flavorless|flavourless"),
    "mash": Topic(
        "mash|potato mash|mashed potato|mashed potatoes|mashed potato topping",
        "brown|golden|crispy|crisp|crunchy|browned|browning|golden brown|crusty",
        "pale|soggy|soft|soft on top"),
}
CLASSES = ("other", "reverse", "supported")
SCOPE = ("other", "direction")


def _pattern(words):
    parts = sorted(words, key=lambda s: (-len(s), s))
    return re.compile(r"\b(?:" + "|".join(map(re.escape, parts)) + r")\b")


_FOODS = {s: name for name, t in TOPICS.items() for s in t.food.split("|")}
_SUBJECT = _pattern(_FOODS)
_OUTCOMES = {
    name: {s: token for field, token in ((t.goal, "golden"), (t.problem, "soggy"))
           for s in field.split("|")}
    for name, t in TOPICS.items()
}
_PROPERTY = {name: _pattern(words) for name, words in _OUTCOMES.items()}


def canonical(question):
    """Preserve word order and polarity. No single topic or property means no vote."""
    if not isinstance(question, str) or not 1 <= len(question) <= 300:
        return None
    q = " ".join(question.lower().replace("’", "'").split())
    foods = {_FOODS[s] for s in _SUBJECT.findall(q)}
    if len(foods) != 1:
        return None
    name = foods.pop()
    text = _SUBJECT.sub("food", q)
    prop = _PROPERTY[name]
    outcomes = {_OUTCOMES[name][s] for s in prop.findall(text)}
    if len(outcomes) != 1:
        return None
    return name, prop.sub(outcomes.pop(), text)


def fit(questions, raw, masked, labels):
    coded = [canonical(q) for q in questions]
    if any(item is None for item in coded):
        raise ValueError("Unresolved training subject or property")
    if any(np.shape(x) != (len(labels), 384) for x in (raw, masked)):
        raise ValueError("Invalid encoder dimensions")
    texts = [item[1] for item in coded]
    vocab = vocabulary(texts)
    scope = ["other" if label == "other" else "direction" for label in labels]
    heads = {
        "raw": fit_balanced(raw, labels, CLASSES),
        "masked": fit_balanced(masked, labels, CLASSES),
        "scope": fit_balanced(masked, scope, SCOPE),
        "words": fit_balanced(matrix(texts, vocab), labels, CLASSES),
    }
    return vocab, heads


def predict(questions, raw, masked, vocab, heads):
    coded = [canonical(q) for q in questions]
    texts = [c[1] if c else "unknown" for c in coded]
    features = {"words": matrix(texts, vocab), "raw": raw, "masked": masked, "scope": masked}
    if set(heads) != set(features) or any(len(x) != len(questions) for x in features.values()):
        raise ValueError("Inconsistent evaluation batch")
    result = {}
    for kind, x in features.items():
        classes = SCOPE if kind == "scope" else CLASSES
        result[kind] = scores(x, *heads[kind], classes)
    for i, code in enumerate(coded):
        p = {k: v[i].tolist() for k, v in result.items()}
        votes = {k: bool(code and v[-1] >= 0.80) for k, v in p.items()}
        votes["consensus"] = votes["masked"] and votes["scope"] and votes["words"]
        yield code, p, votes
