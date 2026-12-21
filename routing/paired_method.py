"""Offline method classifier with a within-topic ranking loss."""

from collections import Counter

import numpy as np

from routing.recipe_vote import RecipeVote, eligible, examples, features


def _validated(groups, pairs):
    used = set()
    result = []
    for left, right in pairs:
        a, b = tuple(left), tuple(right)
        if (a not in groups or b not in groups
                or a in used or b in used or not groups[a][0] or groups[b][0]
                or groups[a][1] != groups[b][1]):
            raise ValueError("Expected disjoint method and control pairs within folds")
        used.update((a, b))
        result.append((a, b))
    if not result:
        raise ValueError("Missing method pairs")
    return result


def _fit(labels, pairs):
    import torch
    from torch.nn import functional as fn

    counts = Counter(labels.values())
    if len(counts) != 2 or not pairs:
        raise ValueError("Training split requires both labels and a pair")
    words = {t for row, y in labels.items() if y for t in row if t.isalpha()}
    bags = [features(tokens) for tokens in labels]
    frequencies = Counter(term for bag in bags for term in bag)
    vocab = sorted(term for term, count in frequencies.items() if count >= 2)
    if not vocab:
        raise ValueError("No repeated features")
    cols = {term: j for j, term in enumerate(vocab)}
    entries = [(i, cols[t]) for i, bag in enumerate(bags) for t in sorted(bag) if t in cols]
    x = torch.sparse_coo_tensor(
        torch.tensor(entries).T, torch.ones(len(entries), dtype=torch.float64),
        (len(labels), len(cols)), is_coalesced=True, check_invariants=True,
    )
    index = {t: i for i, t in enumerate(labels)}
    positive, negative = torch.tensor([(index[a], index[b]) for a, b in pairs]).T
    y = torch.tensor(list(labels.values()), dtype=torch.float64)
    balance = torch.tensor([len(labels) / (2 * counts[t]) for t in labels.values()],
                           dtype=torch.float64)
    weights = torch.zeros((len(cols), 1), dtype=torch.float64, requires_grad=True)
    optimizer = torch.optim.LBFGS([weights], max_iter=120, line_search_fn="strong_wolfe")

    def objective():
        optimizer.zero_grad()
        logits = torch.sparse.mm(x, weights)[:, 0]
        point = fn.binary_cross_entropy_with_logits(logits, y, weight=balance, reduction="sum")
        ranking = fn.softplus(1 + logits[negative] - logits[positive]).sum()
        loss = point + ranking + 0.08 * weights.square().sum()
        if not torch.isfinite(loss):
            raise ValueError("Nonfinite ranking loss")
        loss.backward()
        return loss

    optimizer.step(objective)
    w = weights.detach().numpy()[:, 0]
    scale = float(np.max(np.abs(w))) / 127 or 1.0
    values = np.rint(w / scale).astype(int).tolist()
    return RecipeVote(words, dict(zip(vocab, values, strict=True)), scale, 0.8)


def fit(data, pairs):
    """Hold out each family together and set the cutoff on quantized scores."""
    groups = examples(data)
    paired = _validated(groups, pairs)
    labels = {k: y for k, (y, _) in groups.items()}
    held = {}
    for fold in sorted({f for _, f in groups.values()}):
        train = {k: y for k, (y, f) in groups.items() if f != fold}
        model = _fit(train, [(a, b) for a, b in paired if a in train])
        for tokens in groups:
            if tokens not in train:
                held[tokens] = (model.score(tokens), eligible(tokens, model.words))
    threshold = max([0.8] + [s for k, (s, ok) in held.items() if ok and not labels[k]])
    model = _fit(labels, paired)
    return RecipeVote(model.words, model.coefficients, model.scale, threshold), held
