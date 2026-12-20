"""Local intent classification for private trials. Never generates answers."""
from pathlib import Path

import numpy as np

LABELS = ("cook", "recipe", "nutrition", "pantry", "health", "vision", "other")


class Encoder:
    def __init__(self, directory):
        import torch
        from transformers import AutoModel, AutoTokenizer

        torch.set_num_threads(4)
        options = dict(local_files_only=True, trust_remote_code=False)
        self.tokens = AutoTokenizer.from_pretrained(directory, **options)
        self.model = AutoModel.from_pretrained(directory, use_safetensors=True, **options).eval()

    def __call__(self, messages):
        import torch

        result = []
        with torch.inference_mode():
            for i in range(0, len(messages), 32):
                batch = ["query: " + s for s in messages[i:i + 32]]
                data = self.tokens(batch, padding=True, return_tensors="pt")
                if data.input_ids.size(1) > 256:
                    raise ValueError("Message too long to route without losing context")
                states = self.model(**data).last_hidden_state
                mask = data.attention_mask.unsqueeze(-1)
                mean = (states * mask).sum(1) / mask.sum(1)
                result.append(torch.nn.functional.normalize(mean).numpy())
        return np.concatenate(result)


def fit(features, labels, penalty=0.08):
    """Ridge regression with unpenalized intercept and one output per intent."""
    x = np.asarray(features, dtype=np.float64)
    y = np.asarray(labels, dtype=np.float64)
    if x.ndim != 2 or y.shape != (len(x), len(LABELS)) or not len(x):
        raise ValueError("Inconsistent training set")
    if not np.isin(y, [0, 1]).all() or not y.any(1).all() or not y.any(0).all():
        raise ValueError("Expected nonempty labels with examples for every intent")
    offset = x.mean(0)
    x = x - offset
    matrix = x.T @ x + penalty * np.eye(x.shape[1])
    w = np.linalg.solve(matrix, x.T @ (y - y.mean(0)))
    return w, y.mean(0) - offset @ w


def fit_logistic(features, labels):
    """Fit independent binary classifiers without giving extra votes to mixtures."""
    import torch
    from torch.nn import functional as fn

    torch.set_num_threads(4)
    x = torch.as_tensor(features, dtype=torch.float64)
    y = torch.as_tensor(labels, dtype=torch.float64)
    if x.ndim != 2 or y.shape != (len(x), len(LABELS)) or not len(x):
        raise ValueError("Inconsistent training set")
    if not ((y == 0) | (y == 1)).all() or not y.any(1).all() or not y.any(0).all():
        raise ValueError("Invalid training labels")
    mean = x.mean(0)
    x = x - mean
    weight = torch.zeros((x.size(1), y.size(1)), dtype=x.dtype, requires_grad=True)
    bias = torch.zeros(y.size(1), dtype=x.dtype, requires_grad=True)
    optimizer = torch.optim.LBFGS([weight, bias], max_iter=150, line_search_fn="strong_wolfe")

    def loss():
        optimizer.zero_grad()
        costs = fn.binary_cross_entropy_with_logits(x @ weight + bias, y, reduction="none")
        objective = (costs.sum(1) / y.sum(1)).sum() + 0.003 * weight.square().sum()
        objective.backward()
        return objective

    optimizer.step(loss)
    return weight.detach().numpy(), (bias - mean @ weight).detach().numpy()


def save(path, weights, bias):
    with Path(path).open("xb") as stream:
        np.savez(stream, labels=LABELS, weights=weights, bias=bias)


def load(path):
    with np.load(path, allow_pickle=False) as data:
        if tuple(data["labels"]) != LABELS:
            raise ValueError("Incompatible label order")
        w, b = data["weights"], data["bias"]
        if w.shape != (384, len(LABELS)) or b.shape != (len(LABELS),):
            raise ValueError("Incompatible classifier shape")
        if not np.isfinite(w).all() or not np.isfinite(b).all():
            raise ValueError("Invalid classifier")
        return w, b


def select(scores):
    """Return a set, abstaining on weak signals. Scores are not probabilities."""
    if scores.shape != (len(LABELS),) or not np.isfinite(scores).all():
        return {"other"}
    hits = {label for label, value in zip(LABELS, scores) if value >= 0.38}
    if not hits or "other" in hits:
        return {"other"}
    return hits


def classify(logits):
    """Binary decisions for the logistic head. Abstain on contradictory labels."""
    if logits.shape != (len(LABELS),) or not np.isfinite(logits).all():
        return {"other"}
    hits = {k for k, value in zip(LABELS, logits) if value >= 0}
    return hits if hits and "other" not in hits else {"other"}


class Router:
    def __init__(self, encoder_path, classifier_path):
        self.weights, self.bias = load(classifier_path)
        self.encode = Encoder(encoder_path)

    def route(self, question):
        if not isinstance(question, str) or not question.strip() or len(question) > 1500:
            return {"other"}
        try:
            vector = self.encode([question.strip()])[0]
        except ValueError:
            return {"other"}
        return classify(vector @ self.weights + self.bias)
