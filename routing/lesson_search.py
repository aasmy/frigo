"""English lesson search. Offline predictions are catalog keys, never answers."""
from collections import Counter
import re

import numpy as np

from routing.dialogue import fit_balanced
from routing.technique import scores

LABELS = ("other", "purpose", "oven", "sticky", "release", "enamel",
          "leaveners", "pizza", "fermentation", "citrus", "spinach",
          "tomato", "potato", "gelatin", "broth")
_BLOCK = re.compile(
    r"\b(?:raw meat|undercooked|poison\w*|toxi\w*|burn[st]?|burning|fire|"
    r"smok\w*|crack\w*|chipped|gas leak|explod\w*|mou?ld\w*|expired|"
    r"left out|unsafe|safety|safe|danger\w*|allerg\w*|diabet\w*|vegan|"
    r"gluten|free|avoid\w* eating|without (?:milk|egg\w*|wheat)|baby|"
    r"toddler|children|infant|pregnan\w*|heartburn|symptoms?|diet\w*|"
    r"calor\w*|fat|protein|nutrition\w*|sodium|carbs?|iron levels?|"
    r"how (?:much|many|long|hot)|weight|grams?|time|temperature|"
    r"degrees|translate|buy online|order|shopping|receipt|expiry|"
    r"set a timer|add to my|remind|on my list|in my pantry)\b"
)


def eligible(question):
    if not isinstance(question, str) or not 8 <= len(question) <= 180:
        return False
    text = question.lower().replace("’", "'")
    return bool(re.fullmatch(r"""[a-z ,'"-]+[?!.]*""", text) and
                not _BLOCK.search(text))


def fragments(sentence):
    found = set()
    for word in re.findall("[a-z]+", sentence.lower()):
        found.add(word)
        framed = "^" + word + "$"
        found.update("#" + framed[i:i+3] for i in range(len(word)))
    return found


def vocabulary(questions):
    counts = Counter(t for q in questions for t in fragments(q))
    return sorted(t for t, count in counts.items() if count >= 4)


def encode(questions, vocab):
    if not vocab or sorted(set(vocab)) != list(vocab):
        raise ValueError("Expected a unique ordered vocabulary")
    ids = {token: i for i, token in enumerate(vocab)}
    x = np.zeros((len(questions), len(vocab)), dtype=np.float64)
    for i, question in enumerate(questions):
        for token in fragments(question):
            if token in ids:
                x[i, ids[token]] = 0.5 if token.startswith("#") else 1
    return x / np.maximum(1, np.linalg.norm(x, axis=1, keepdims=True))


def proposal(question, probabilities, threshold):
    p = np.asarray(probabilities)
    if (p.shape != (len(LABELS),) or not np.isfinite(p).all() or
            (p < 0).any() or not np.isclose(p.sum(), 1) or
            not 0.80 <= threshold <= 1.0):
        raise ValueError("Invalid lesson prediction")
    index = int(p.argmax())
    if not eligible(question) or p[index] <= threshold:
        return "other"
    return LABELS[index]


def fit(rows, vectors=None):
    questions = [r["question"] for r in rows]
    labels = [r["label"] for r in rows]
    groups = {}
    for row in rows:
        if groups.setdefault(row["core"], row["fold"]) != row["fold"]:
            raise ValueError("Shared question in multiple folds")
    if len(set(groups.values())) < 2 or len(set(questions)) != len(rows):
        raise ValueError("Expected distinct questions and held-out folds")
    if vectors is not None:
        if (vectors.shape != (len(rows), 384) or not np.isfinite(vectors).all()
                or not np.allclose(np.linalg.norm(vectors, axis=1), 1, atol=1e-5)):
            raise ValueError("Invalid semantic features")

    def matrix(indices):
        if vectors is not None:
            return [], vectors
        words = vocabulary(questions[i] for i in indices)
        return words, encode(questions, words)

    held = np.zeros((len(rows), len(LABELS)))
    threshold = 0.80
    for fold in sorted(set(groups.values())):
        keep = [i for i, r in enumerate(rows) if r["fold"] != fold]
        test = [i for i, r in enumerate(rows) if r["fold"] == fold]
        _, x = matrix(keep)
        head = fit_balanced(x[keep], [labels[i] for i in keep], LABELS)
        held[test] = scores(x[test], *head, LABELS)
        for i in test:
            guess = proposal(questions[i], held[i], 0.80)
            if guess != "other" and guess != labels[i]:
                threshold = max(threshold, float(held[i].max()))
    words, x = matrix(range(len(rows)))
    return fit_balanced(x, labels, LABELS), words, threshold, held
