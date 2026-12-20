"""Offline transfer experiment. Verify an English request against a catalog hit."""
from dataclasses import dataclass
import re

import numpy as np

from routing.catalog import Catalog
from routing.recipe_search import terms

_WORD = re.compile("[a-z]+")
_PLAIN = re.compile(r"[a-z ,&-]+[?.!]?")
_FILLER = set("""
a an the i we me us our my you your could would can please may how do
what is there like love fancy craving looking get want need after have about
find suggest show share give tell teach help explain talk take walk guide
through combine combines make making cook cooking prepare preparing try
put together serve serving eating mix turn build dish meal recipe recipes
idea ideas method steps directions instructions step by tonight this today
evening home morning lunch dinner supper brunch breakfast bowl plate easy
simple classic using featuring includes use uses at that some any with
for in on as from to of over into and plus again made topped sliced chopped
diced folded stirred tossed mixed fresh squeeze bed alongside finished
""".split())
_INTENT = set("""
recipe recipes dish meal ideas method instructions directions steps make making
cook cooking prepare preparing serve serving try combine combines put mix turn
craving fancy looking show teach walk guide share suggest
""".split())
_FORMS = {
    "omelet": "omelette", "veggie": "vegetable", "cheesy": "cheese",
    "garlicky": "garlic", "toasted": "toast",
}
_REWRITE = {
    "what's": "what is", "i'm": "i", "we're": "we", "i'd": "i would",
    "we'd": "we would", "let's": "let us",
}
_CONTRACTION = re.compile(r"\b(?:" + "|".join(map(re.escape, _REWRITE)) + r")\b")


def _food(word):
    result = terms(word)
    if not result:
        return word
    return _FORMS.get(result[0], result[0])


@dataclass(frozen=True)
class Proposal:
    dish: str
    masked: str
    supported: bool

    def verify(self, probability, *, require_support):
        if not np.isfinite(probability) or not 0 <= probability <= 1:
            raise ValueError("Invalid eligibility probability")
        if probability < 0.8 or (require_support and not self.supported):
            return None
        return self.dish


class Search:
    """Hide only words found in the proposed dish. Preserve every other word."""

    def __init__(self, dishes):
        self.catalog = Catalog(dishes)

    def propose(self, question):
        matrix, _ = self.catalog.encode(question)
        best = int(matrix[:, 0].argmax())
        names = self.catalog.titles[best]
        ingredients = self.catalog.items[best]
        allowed = names | ingredients
        text = " ".join(question.lower().replace("’", "'").split())
        text = _CONTRACTION.sub(lambda m: _REWRITE[m[0]], text)
        words = set(_WORD.findall(text))
        food = {_food(w) for w in words - _FILLER}
        masked = _WORD.sub(lambda m: "item" if _food(m[0]) in allowed else m[0], text)
        supported = bool(
            _PLAIN.fullmatch(text)
            and food and food <= allowed
            and (words & _INTENT or (food == names and not words & _FILLER))
            and (names <= food or (len(food) >= 2 and food & names)
                 or len(food & ingredients) >= 2)
            and np.count_nonzero(matrix[:, 0] == matrix[best, 0]) == 1
        )
        return Proposal(self.catalog.ids[best], masked, supported)
