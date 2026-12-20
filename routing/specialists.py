"""Optional English classifiers for choosing bounded help. No response generation."""
from pathlib import Path
import re

import numpy as np

from routing.intent import IntentRouter, combine, normalize, signals
from routing.selector import classify


TOPICS = {
    "nutrition": ("state", "batch", "label"),
    "pantry": ("stock", "shopping", "dates"),
    "safety": ("storage", "personal", "allergen"),
}

_STORAGE = re.compile(
    r"\b(?:sat out|sitting out|power (?:failed|outage|went out|cut)|lost power|"
    r"left .{0,50}out (?:all|for|since|overnight)|"
    r"mou?ldy|mou?ld (?:on|growing)|fuzzy (?:spot|patch)|sour smelling|smells? (?:off|sour|bad)|"
    r"gone bad|spoiled|unrefrigerated|room temperature overnight|out all night)\b"
)
_TRACK = re.compile(r"\b(?:track|log|count|portion|macros?|calories)\b")
_SHARE = re.compile(
    r"\b(?:track|log|count|record|calculate|work out|estimate)\b.{0,55}"
    r"\b(?:my|a|each|one|per|the) (?:portion|serving|share|slice|bowl)\b"
)
_LABEL = re.compile(r"\b(?:servings? per (?:container|package|pack)|nutrition (?:facts|panel|label))\b")
_STOCK = re.compile(
    r"\b(?:check|search|look in) (?:the |my |our )?"
    r"(?:fridge|pantry|cupboard|kitchen|freezer|inventory) for\b"
)


def fit(features, targets, topic):
    """Fit a separate multinomial classifier, including an out-of-domain class."""
    import torch
    torch.set_num_threads(4)
    names = (*TOPICS[topic], "other")
    x = torch.as_tensor(features, dtype=torch.float64)
    if (x.shape != (len(targets), 384) or not torch.isfinite(x).all()
            or set(targets) != set(names)):
        raise ValueError("Incomplete specialist data")
    y = torch.tensor([names.index(label) for label in targets])
    mean = x.mean(0)
    x = x - mean
    w = torch.zeros((384, len(names)), dtype=x.dtype, requires_grad=True)
    b = torch.zeros(len(names), dtype=x.dtype, requires_grad=True)
    solver = torch.optim.LBFGS([w, b], max_iter=150, line_search_fn="strong_wolfe")

    def objective():
        solver.zero_grad()
        error = torch.nn.functional.cross_entropy(x @ w + b, y, reduction="sum")
        loss = error + 0.01 * w.square().sum()
        loss.backward()
        return loss

    solver.step(objective)
    return dict(labels=names, weights=w.detach().numpy(), bias=(b - mean @ w).detach().numpy())


class Specialist:
    def __init__(self, topic, path):
        self.names = (*TOPICS[topic], "other")
        with np.load(path, allow_pickle=False) as data:
            self.w, self.b = data["weights"], data["bias"]
            if (tuple(data["labels"]) != self.names or self.w.shape != (384, len(self.names))
                    or self.b.shape != (len(self.names),) or not np.isfinite(self.w).all()
                    or not np.isfinite(self.b).all()):
                raise ValueError("Invalid specialist")

    def predict(self, vector):
        scores = vector @ self.w + self.b
        if not np.isfinite(scores).all():
            return None
        best = scores.argmax()
        if best == len(self.names) - 1 or scores[best] - np.sort(scores)[-2] < 1.0:
            return None
        return self.names[best]


class Specialists:
    def __init__(self, directory):
        self.heads = {k: Specialist(k, Path(directory) / (k + ".npz")) for k in TOPICS}

    def choose(self, question, vector, routes):
        # Never divert an existing caution or a photo scan. Only the app can
        # answer a weighed portion or actually change a shopping list.
        if (not re.search("[a-zA-Z]", question)
                or any(c.isalpha() and not c.isascii() for c in question)):
            return None
        text = normalize(question)
        if "health" in routes and signals["health"].search(text):
            return None
        if _STORAGE.search(text):
            return "storage"
        if routes & {"health", "vision"}:
            return None
        risk = self.heads["safety"].predict(vector)
        if risk:
            return risk
        if len(routes) != 1:
            return None
        if routes <= {"other", "pantry", "nutrition"} and _LABEL.search(text):
            return "label"
        if (routes <= {"other", "pantry", "nutrition", "cook"} and _SHARE.search(text)
                and not signals["pantry"].search(text)):
            return "batch"
        if routes == {"nutrition"}:
            return self.heads["nutrition"].predict(vector)
        if routes == {"pantry"}:
            if _STOCK.search(text):
                return "stock"
            return self.heads["pantry"].predict(vector)
        if routes == {"cook"} and _TRACK.search(text):
            return self.heads["nutrition"].predict(vector)
        if routes == {"other"}:
            found = [self.heads[k].predict(vector) for k in ("nutrition", "pantry")]
            if found.count(None) == 1:
                return found[0] or found[1]
        return None


class SpecialistRouter(IntentRouter):
    """Run the main router and the local classifiers on the same embedding."""
    def __init__(self, encoder_path, classifier_path, specialist_dir):
        super().__init__(encoder_path, classifier_path)
        self.specialists = Specialists(specialist_dir)

    def route(self, question):
        if not isinstance(question, str) or not question.strip() or len(question) > 1500:
            return {"other"}
        # Isolate the ingredient name for classification without masking a
        # separate medical phrase such as "kidney beans with kidney disease".
        prompt = re.sub(r"\bkidney[ -]+(beans?)\b", r"\1", question.strip(), flags=re.I)
        try:
            vector = self.encode([prompt])[0]
        except ValueError:
            return {"other"}
        routes = combine(question, classify(vector @ self.weights + self.bias))
        kind = self.specialists.choose(question, vector, routes)
        if kind == "personal":
            return {"health"}
        return {kind} if kind else routes
