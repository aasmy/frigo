"""Local cooking request experiment. Classify intent before using attribute sign."""
from dataclasses import dataclass
import re

import numpy as np

from routing.cooking_direction import canonical
from routing.dialogue import fit_balanced
from routing.technique import matrix, scores, vocabulary

LABELS = ("other", "avoid", "seek")
_PROPERTY = re.compile(r"\b(golden|soggy)\b")
_WORDS = re.compile(r"[a-z]+")
# An opaque modifier is grounds to abstain even if both heads agree.
_ALLOWED = frozenset("""
a an the my our me we i you your us this that some these those it them its their
and or when while before after as then because but if just still also yet every
in on at for by from to with without into out of up off down around apart
want wanted would like love prefer wish hate dislike trying try aim aiming goal
how why what any can could should do does did is am was are were be being been
make making makes made get gets getting got give giving turn turning turns turned
cook cooks cooking cooked end ends ending ended came come comes coming
stop avoid prevent keep keeps keeping going go goes gone ever always never
ensure sure advice help tips ideas pointers tip trick fix change need needn't
possible way best easy anything please show explain tell know wrong happened
texture finish look feel feels taste tasting too less more enough overly
so very quite really pretty every time a bit little again together instead
all same even not rather usual exactly much better nice good simple
food result top surface layer edges inside pieces strands pot pan oven
water boiling boil boils fry warm heat simmer simmers stove
d t s m re ve ll don doesn didn won wouldn can cannot should
""".split())


@dataclass(frozen=True)
class Request:
    topic: str
    prompt: str
    desired: bool

    def label(self, verdict):
        if verdict == "other":
            return verdict
        if verdict not in {"supported", "reverse"}:
            raise ValueError("Unexpected cooking verdict")
        return "seek" if (verdict == "supported") == self.desired else "avoid"

    def in_scope(self):
        return bool(re.fullmatch(r"[a-z ,.!?'\-]+", self.prompt)
                    and not set(_WORDS.findall(self.prompt)) - _ALLOWED
                    and not re.search(r"\b(?:how (?:much|many)|how long|what time)\b", self.prompt))


def parse(question):
    code = canonical(question)
    if not code:
        return None
    topic, normalized = code
    properties = set(_PROPERTY.findall(normalized))
    if len(properties) != 1:
        return None
    return Request(topic, _PROPERTY.sub("result", normalized), properties.pop() == "golden")


def train(requests, vectors, verdicts):
    if (not requests or any(r is None for r in requests)
            or np.shape(vectors) != (len(requests), 384)):
        raise ValueError("One embedding per recognized cooking goal required")
    labels = [r.label(v) for r, v in zip(requests, verdicts, strict=True)]
    prompts = [r.prompt for r in requests]
    vocab = vocabulary(prompts)
    return vocab, {
        "words": fit_balanced(matrix(prompts, vocab), labels, LABELS),
        "semantic": fit_balanced(vectors, labels, LABELS),
    }


def decisions(request, words, semantic):
    def confident(p):
        p = np.asarray(p)
        if (p.shape != (len(LABELS),) or not np.isfinite(p).all() or not np.isclose(p.sum(), 1)
                or p.min() < 0 or p.max() > 1):
            raise ValueError("Invalid stance scores")
        return LABELS[p.argmax()] if p.max() >= .80 else None

    a, b = confident(words), confident(semantic)
    wanted = request.label("supported") if request else "unsupported"
    left, right = a == wanted, b == wanted
    return dict(words=left, semantic=right, agreement=left and right,
                checked=bool(request and request.in_scope() and (left or right)
                             and (a is None or b is None or a == b)))


def predict(requests, vectors, vocab, heads):
    if set(heads) != {"words", "semantic"} or np.shape(vectors) != (len(requests), 384):
        raise ValueError("Invalid classifier or embedding batch")
    x = matrix([r.prompt if r else "unknown" for r in requests], vocab)
    words = scores(x, *heads["words"], LABELS)
    semantic = scores(vectors, *heads["semantic"], LABELS)
    for req, a, b in zip(requests, words, semantic, strict=True):
        yield dict(words=a.tolist(), semantic=b.tolist()), decisions(req, a, b)
