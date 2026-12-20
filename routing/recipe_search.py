"""Offline ranking experiment for recipe IDs. No instructions or amounts."""
from collections import Counter, defaultdict
from dataclasses import dataclass
import math
import re
import unicodedata

import numpy as np


@dataclass(frozen=True)
class Dish:
    id: str
    title: str
    ingredients: tuple[str, ...]
    category: str = ""
    area: str = ""


_IGNORE = set("a an and or of the with in from for on to recipe recipes".split())
_FORMS = {
    "tomatoes": "tomato", "potatoes": "potato", "leaves": "leaf",
    "chillies": "chilli", "chili": "chilli", "chilies": "chilli",
    "berries": "berry", "yoghurt": "yogurt", "aubergine": "eggplant",
    "courgette": "zucchini", "prawns": "shrimp", "prawn": "shrimp",
}
_BLOCK = re.compile(
    r"\b(?:no|not|never|none|or|except|only|omit|avoid|skip|hold|without|"
    r"substitut\w*|instead|exclude\w*|replace\w*|free|less|low|high|under|"
    r"vegan|vegetarian|halal|kosher|celiac|allerg\w*|intoleran\w*|safe\w*|"
    r"protein|sodium|calori\w*|kcal|carbs?|macros?|fat|nutri\w*|diabet\w*|"
    r"health\w*|pregnan\w*|grams?|ounces?|cups?|weight|minutes?|hours?|"
    r"order|delivery|buy|photo|picture|shopping|inventory)\b"
)
_INTRO = re.compile(
    r"^(?:please )?(?:(?:can|could|would) you )?"
    r"(?:(?:suggest|show|give|find|recommend|share)(?: me| us)? |"
    r"(?:i|we)(?:'d| would) (?:like|love) (?:to (?:cook|make|prepare) )?|"
    r"(?:i|we) (?:want|need) |"
    r"(?:i'm|i am|we're|we are) (?:craving|looking for) |"
    r"how (?:do|can) (?:i|we) (?:cook|make|prepare) |"
    r"what (?:can|could) (?:i|we) (?:cook|make|prepare) (?:with|using) )"
)


def _word(word):
    if word in _FORMS:
        return _FORMS[word]
    if len(word) > 3 and word.endswith("s") and not word.endswith(("ss", "us", "is")):
        return word[:-1]
    return word


def terms(text):
    plain = unicodedata.normalize("NFKD", text.casefold())
    plain = "".join(c for c in plain if not unicodedata.combining(c))
    return tuple(_word(w) for w in re.findall("[a-z]+", plain) if w not in _IGNORE)


def request_terms(text):
    """Accept only short, affirmative English searches in this trial."""
    if not isinstance(text, str) or len(text) > 180:
        return ()
    text = " ".join(text.lower().replace("’", "'").split())
    if _BLOCK.search(text):
        return ()
    # Expand only a known affirmative opening. Reject other apostrophes
    # instead of losing negation or accepting an ambiguous follow-up.
    text = _INTRO.sub("", text)
    if not re.fullmatch(r"[a-z ,&-]+[.!?]?", text):
        return ()
    text = re.sub(r"\b(?:dish|using|please)\b", " ", text)
    return terms(text)


def fit_ranker(differences, penalty=0.01):
    """Fit pairwise logistic loss on preferred minus competing features."""
    import torch
    torch.set_num_threads(2)
    x = torch.as_tensor(np.asarray(differences), dtype=torch.float64)
    if (x.ndim != 2 or x.shape[1] != Index.width or not len(x)
            or not torch.isfinite(x).all() or not math.isfinite(penalty) or penalty <= 0):
        raise ValueError("Invalid recipe comparisons")
    weights = torch.zeros(Index.width, dtype=x.dtype, requires_grad=True)
    solver = torch.optim.LBFGS([weights], max_iter=120, line_search_fn="strong_wolfe")

    def objective():
        solver.zero_grad()
        loss = torch.nn.functional.softplus(-(x @ weights)).mean()
        loss = loss + penalty * weights.square().sum()
        loss.backward()
        return loss

    solver.step(objective)
    return weights.detach().numpy().copy()


class Index:
    """Require every search term before letting the learned score order matches."""
    width = 10

    def __init__(self, dishes):
        self.fields = {}
        self.postings = defaultdict(set)
        for dish in dishes:
            title = terms(dish.title)
            items = tuple(terms(i) for i in dish.ingredients)
            if not (dish.id and title and any(items)) or dish.id in self.fields:
                raise ValueError("Missing or repeated dish")
            info = set(terms(dish.category) + terms(dish.area))
            ingredients = set().union(*items)
            tokens = title + tuple(w for item in items for w in item) + tuple(info)
            self.fields[dish.id] = title, items, ingredients, info, Counter(tokens)
            for word in set(tokens):
                self.postings[word].add(dish.id)
        if not self.fields:
            raise ValueError("Empty catalog")
        self.mean_size = np.mean([sum(d[-1].values()) for d in self.fields.values()])

    def features(self, query, key):
        title, items, ingredients, info, counts = self.fields[key]
        words = set(query)
        names = set(title)
        n = len(words)
        # The first feature also serves as a standalone BM25 baseline.
        length = sum(counts.values()) / self.mean_size
        lexical = sum(
            math.log((len(self.fields) + 1) / (len(self.postings.get(w, ())) + 0.5))
            * 2.2 * counts[w] / (counts[w] + 1.2 * (0.25 + 0.75 * length))
            for w in sorted(words)
        )
        early = set().union(*items[:3])
        return np.array([
            lexical / n, query == title, names == words,
            len(words & names) / n, len(words & names) / len(names),
            len(words & ingredients) / n, len(words & early) / n,
            len(words & info) / n, len(words & counts.keys()) / n,
            len(words & ingredients) / len(ingredients),
        ], dtype=float)

    def search(self, text, weights):
        weights = np.asarray(weights, dtype=float)
        if weights.shape != (self.width,) or not np.isfinite(weights).all():
            raise ValueError("Invalid recipe weights")
        query = request_terms(text)
        if not query:
            return []
        matches = set.intersection(*(self.postings.get(w, set()) for w in set(query)))
        scores = {k: float(self.features(query, k) @ weights) for k in matches}
        if not all(math.isfinite(v) for v in scores.values()):
            raise ValueError("Invalid recipe scores")
        return sorted(matches, key=lambda k: (-scores[k], k))
