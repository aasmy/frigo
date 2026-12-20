"""Learn a shared English recipe match score with an explicit decline choice."""
from pathlib import Path
import re

import numpy as np

from routing.recipe_search import Index, terms

# Focus on the food words. Keep negation, extra products, cooking restrictions,
# actions and numeric requests outside the affirmative vocabulary.
_FRAME = set("""
a an the i we me us our my you your can could would please love like fancy
craving feel looking find suggest give help show teach walk through guide
share tell about what how do make prepare cook put together try see get have
want need making preparing cooking something recipe recipes dish meal method
directions idea ideas instructions step steps tonight today supper lunch
brunch dinner breakfast using use featuring served topped plate bowl in on
and over at home mixed tossed sliced diced warm fresh easy simple again
is there any some that this it from into with of to for
""".split())
_FILLER = set(terms(" ".join(sorted(_FRAME))))
_ASK = set("""
make cook prepare preparing making cooking recipe recipes directions steps method
instructions meal dish ideas idea try show walk teach suggest guide find put
""".split())
_FORMS = {
    "omelet": "omelette", "veggie": "vegetable", "cheesy": "cheese",
    "garlicky": "garlic", "toasted": "toast",
}
_WORDS = re.compile(r"[a-z]+")
_PLAIN = re.compile(r"[a-z ,&-]+[.?!]?")
_DIM = 384


def _tokens(text):
    return tuple(_FORMS.get(w, w) for w in terms(text) if w not in _FILLER)


def _vector(values, shape):
    array = np.asarray(values, dtype=np.float64)
    if (array.shape != shape or not np.isfinite(array).all()
            or not np.allclose(np.linalg.norm(array, axis=-1), 1, atol=1e-5)):
        raise ValueError("Expected normalized embeddings")
    return array


class Catalog:
    """Input order is local to a query. No column identifies a particular dish."""

    def __init__(self, dishes):
        dishes = tuple(dishes)
        self.index = Index(dishes)
        self.ids = tuple(self.index.fields)
        self.titles = [set(_tokens(d.title)) for d in dishes]
        self.items = [set(_tokens(" ".join(d.ingredients))) for d in dishes]
        if not all(self.titles) or not all(self.items):
            raise ValueError("Expected food words in each entry")

    def encode(self, question, *, query=None, entries=None):
        if not isinstance(question, str) or not 1 <= len(question) <= 300:
            raise ValueError("Missing or oversized question")
        text = " ".join(question.lower().replace("’", "'").split())
        text = re.sub(r"\b(i|we)'d\b", r"\1 would", text)
        text = re.sub(r"\b(i'm|we're)\b", "i", text)
        tokens = _tokens(text)
        words = set(tokens)
        plain = _PLAIN.fullmatch(text) is not None
        framed = bool(set(_WORDS.findall(text)) & _ASK)
        support, features = [], []
        for i, key in enumerate(self.ids):
            title, items = self.titles[i], self.items[i]
            union = title | items
            missed = words - union
            overlap = len(words & title)
            exact = words == title
            n = max(len(words), 1)
            match = self.index.features(tokens, key) if tokens else np.zeros(Index.width)
            features.append([
                *match, exact, len(missed), len(missed) / n, not missed, not plain,
                framed, min(4, overlap), overlap / len(title), overlap / n,
                min(4, len(words & items)), min(4, len(words)), bool(words), 1,
            ])
            if (plain and not missed and (framed or (exact and set(terms(text)) == title))
                    and (title <= words or (len(words) >= 2 and overlap >= 1))):
                support.append(key)
        matrix = np.array(features, dtype=np.float64)
        if query is not None or entries is not None:
            x = _vector(query, (_DIM,))
            scores = _vector(entries, (len(self.ids), _DIM)) @ x
            extra = np.broadcast_to(x, (len(self.ids), _DIM))
            matrix = np.column_stack((matrix, scores, scores - scores.mean(), extra))
        return matrix, support[0] if len(support) == 1 else None


class Ranker:
    """Listwise softmax. A fixed zero score competes with all candidate scores."""

    def __init__(self, weights):
        self.weights = np.asarray(weights, dtype=np.float64)
        if (self.weights.ndim != 1 or not self.weights.size
                or not np.isfinite(self.weights).all()):
            raise ValueError("Invalid parameters")

    @classmethod
    def fit(cls, matrices, indices, penalty=0.001):
        import torch
        x = torch.as_tensor(np.asarray(matrices), dtype=torch.float64)
        targets = np.asarray(indices)
        if (x.ndim != 3 or min(x.shape) < 1 or not torch.isfinite(x).all()
                or targets.shape != (len(x),) or targets.dtype.kind not in "iu"
                or not np.isin(targets, np.arange(x.shape[1] + 1)).all()
                or not (targets == x.shape[1]).any() or not (targets < x.shape[1]).any()
                or not np.isfinite(penalty) or penalty <= 0):
            raise ValueError("Invalid catalog training examples")
        y = torch.as_tensor(targets, dtype=torch.long)
        w = torch.zeros(x.shape[-1], dtype=x.dtype, requires_grad=True)
        solver = torch.optim.LBFGS([w], max_iter=160, line_search_fn="strong_wolfe")

        def objective():
            solver.zero_grad()
            logits = torch.nn.functional.pad(x @ w, (0, 1))
            loss = torch.nn.functional.cross_entropy(logits, y)
            loss = loss + penalty * w.square().sum() / 2
            loss.backward()
            return loss

        solver.step(objective)
        return cls(w.detach().numpy())

    def save(self, path):
        with Path(path).open("xb") as stream:
            np.save(stream, self.weights, allow_pickle=False)

    @classmethod
    def load(cls, path):
        return cls(np.load(path, allow_pickle=False))

    def probabilities(self, matrix):
        x = np.asarray(matrix, dtype=np.float64)
        if (x.ndim != 2 or not len(x) or x.shape[1] != len(self.weights)
                or not np.isfinite(x).all()):
            raise ValueError("Invalid feature matrix")
        logits = np.append(x @ self.weights, 0.)
        if not np.isfinite(logits).all():
            raise ValueError("Non-finite score")
        exp = np.exp(logits - logits.max())
        return exp / exp.sum()

    def suggest(self, catalog, question, **embeddings):
        matrix, support = catalog.encode(question, **embeddings)
        if support is None:
            return None
        scores = self.probabilities(matrix)
        i = catalog.ids.index(support)
        if scores[i] < 0.80 or scores[i] - np.delete(scores, i).max() < 0.40:
            return None
        return support
