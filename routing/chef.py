"""English recipe retrieval. Output is an existing local ID or no selection."""
import re

import numpy as np

from routing.intent import normalize

# Require positive evidence of the dish in addition to the classifier.
# No catalog item can be substituted just because it has a similar name.
DISHES = {
    "local-chicken-avocado-rice-bowl": ("chicken", "avocado", "rice"),
    "local-creamy-chicken-pasta": ("chicken", "pasta"),
    "local-vegetable-omelette": ("omelette",),
    "local-avocado-egg-toast": ("avocado", "egg", "toast"),
    "local-one-pan-chicken-vegetables": ("chicken", "vegetables"),
    "local-tomato-spinach-pasta": ("tomato", "spinach", "pasta"),
    "local-greek-yogurt-breakfast-bowl": ("yogurt",),
    "local-salmon-rice-bowl": ("salmon", "rice"),
}
_alias = {
    "eggs": "egg", "omelet": "omelette", "tomatoes": "tomato",
    "veggies": "vegetables", "veg": "vegetables", "veggie": "vegetables",
    "vegetable": "vegetables", "yoghurt": "yogurt", "bananas": "banana",
    "avocados": "avocado",
}
_filler = set("""
a an the some of for i am me my we our could can would you please give share find make making
prepare cook need like love want looking craving have get suggest recommend show
teach tell how do to what about using use with and in on from at today tonight
this morning dish dishes idea ideas dinner supper lunch breakfast brunch snack
recipe recipes meal bowl style simple easy homemade quick classic something
instructions directions steps method ingredients full guide through walk step by home
""".split())
_optional = {
    "local-creamy-chicken-pasta": {"creamy", "cheese"},
    "local-vegetable-omelette": {"vegetables", "spinach", "cheese", "egg"},
    "local-avocado-egg-toast": {"bread"},
    "local-one-pan-chicken-vegetables": {"one", "pan", "sheet", "roast", "roasted", "carrots"},
    "local-greek-yogurt-breakfast-bowl": {"greek", "banana", "apple", "apples"},
    "local-salmon-rice-bowl": {"spinach"},
}


def _request(text):
    clean = normalize(text).replace("’", "'")
    clean = re.sub(r"^(i|we)'d (?=like |love )", r"\1 would ", clean)
    return re.sub(r"^(?:i'm|we're) (?=craving |looking for )", "", clean)


def candidate(text):
    # Unknown words can be restrictions. Abstain instead of silently dropping
    # them, including unexpected ingredients, quantities and negations.
    clean = _request(text)
    if not re.fullmatch(r"[a-z ,.!?&-]+", clean):
        return None
    words = {_alias.get(word, word) for word in re.findall("[a-z]+", clean)} - _filler
    if "yogurt" in words and not words.intersection({"greek", "banana"}):
        return None
    matches = [
        key for key, required in DISHES.items()
        if set(required) <= words <= set(required).union(_optional.get(key, ()))
    ]
    return matches[0] if len(matches) == 1 else None


def train(features, targets):
    x = np.asarray(features, dtype=np.float64)
    y = np.asarray(targets)
    if (x.shape != (len(y), 384) or len(y) == 0 or not np.isfinite(x).all()
            or set(y) != set(DISHES) | {"other"}):
        raise ValueError("Missing or invalid recipe classes")
    labels = np.array([*DISHES, "other"])
    mean = x.mean(0)
    x = x - mean
    one_hot = (y[:, None] == labels).astype(float)
    w = np.linalg.solve(x.T @ x + 0.04 * np.eye(x.shape[1]), x.T @ one_hot)
    return dict(weights=w, bias=one_hot.mean(0) - mean @ w, labels=labels)


class Eligibility:
    """A separate veto for requests that resemble dishes but ask for something else."""
    def __init__(self, path):
        with np.load(path, allow_pickle=False) as data:
            self.w, self.bias = data["weights"], data["bias"]
        if (self.w.shape != (384,) or self.bias.shape != ()
                or not np.isfinite(self.w).all() or not np.isfinite(self.bias)):
            raise ValueError("Invalid eligibility classifier")

    def allows(self, vector):
        score = vector @ self.w + self.bias
        return bool(np.isfinite(score) and score >= 0)


class Chef:
    def __init__(self, encoder, path, eligibility=None):
        self.encoder = encoder
        self.eligibility = eligibility
        with np.load(path, allow_pickle=False) as model:
            self.w, self.bias = model["weights"], model["bias"]
            self.labels = tuple(model["labels"].tolist())
        if (self.labels != (*DISHES, "other") or self.w.shape != (384, len(self.labels))
                or self.bias.shape != (len(self.labels),) or not np.isfinite(self.w).all()
                or not np.isfinite(self.bias).all()):
            raise ValueError("Invalid recipe index")

    def select(self, text):
        if not isinstance(text, str) or not text or len(text) > 500:
            return None
        dish = candidate(text)
        if dish is None:
            return None
        vector = self.encoder([text])[0]
        if self.eligibility is not None and not self.eligibility.allows(vector):
            return None
        scores = vector @ self.w + self.bias
        best = int(scores.argmax())
        if (not np.isfinite(scores).all() or self.labels[best] != dish
                or scores[best] < 0.40):
            return None
        if scores[best] - np.sort(scores)[-2] >= 0.12:
            return dish
        # For a close call, require the same result with a clear margin on
        # the explicit dish request after dropping only conversational framing.
        request = re.fullmatch(
            r"(?:i|we) would (?:like|love) (?:a |an )?([a-z -]+ recipe)"
            r"(?: for (?:breakfast|brunch|lunch|dinner|supper))?(?: please)?[.!?]*",
            _request(text),
        )
        if not request or candidate(request[1]) != dish:
            return None
        check = self.encoder([request[1]])[0] @ self.w + self.bias
        if (np.isfinite(check).all() and check[best] >= 0.40
                and check[best] - np.sort(check)[-2] >= 0.12):
            return dish
        return None
