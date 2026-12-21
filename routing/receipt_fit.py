"""Fit small quantized trees to numerical receipt rows, with no text vocabulary."""

import base64
from collections import Counter
from dataclasses import dataclass
import hashlib
import struct
import zlib

import numpy as np


WIDTH = 34
DEPTH = 4
SCALE = 128


@dataclass(frozen=True)
class Tree:
    tests: tuple
    leaves: tuple

    def scores(self, x):
        leaf = np.zeros(len(x), dtype=np.int32)
        for column, cut in self.tests:
            leaf = 2 * leaf + (x[:, column] > cut)
        return np.asarray(self.leaves)[leaf]


def pack(trees, threshold):
    if not 1 <= len(trees) <= 96 or not -32768 <= threshold < 0:
        raise ValueError("Invalid receipt ensemble")
    data = bytearray(struct.pack("<BBBh", 1, WIDTH, len(trees), threshold))
    for tree in trees:
        if len(tree.tests) != DEPTH or len(tree.leaves) != 1 << DEPTH:
            raise ValueError("Invalid tree shape")
        for column, cut in tree.tests:
            if not 0 <= column < WIDTH or not 0 <= cut <= 126:
                raise ValueError("Invalid feature or split")
            data.extend((column, cut))
        data.extend(struct.pack("<16b", *tree.leaves))
    data.extend(struct.pack("<I", zlib.crc32(data)))
    return base64.b64encode(data).decode("ascii")


def merchant_folds(groups, folds=5):
    """Assign whole merchant families before fitting, independent of row order."""
    if folds < 2 or any(not isinstance(g, str) or not g.strip() for g in groups):
        raise ValueError("Invalid merchant split")
    keys = sorted(set(groups), key=lambda g: hashlib.sha256(g.encode()).digest())
    if len(keys) < folds:
        raise ValueError("Too few merchants for independent folds")
    assignment = {key: i % folds for i, key in enumerate(keys)}
    return np.asarray([assignment[g] for g in groups])


def merchant_weights(groups, weights):
    """Reduce the influence of frequent layouts using the fit partition only."""
    weights = np.asarray(weights, dtype=np.float64)
    if (weights.shape != (len(groups),) or not len(groups)
            or not np.isfinite(weights).all() or np.any(weights <= 0)):
        raise ValueError("Invalid row weights")
    counts = Counter(groups)
    sizes = np.asarray([counts[g] for g in groups])
    # Square-root weighting softens the imbalance. Cap the boost for tiny shops.
    adjusted = weights * np.sqrt(np.median(list(counts.values())) / sizes).clip(.1, 3)
    return adjusted * (weights.sum() / adjusted.sum())


def pad_layout(rows, before, after):
    """Perturb position features only. Use the same offsets per receipt."""
    rows = np.asarray(rows)
    before, after = np.asarray(before), np.asarray(after)
    if (rows.ndim != 2 or rows.shape[1] != WIDTH
            or any(not np.issubdtype(a.dtype, np.integer) or np.any(a < 0)
                   for a in (rows, before, after))
            or any(a.shape not in ((), (len(rows),)) or np.any(a > 512)
                   for a in (before, after))):
        raise ValueError("Invalid layout padding")
    padded = rows.astype(np.int64)
    if np.any(padded[:, 0] + padded[:, 1] + 1 != padded[:, 3]):
        raise ValueError("Inconsistent receipt length")
    padded[:, 0] += before.astype(np.int64)
    padded[:, 1] += after.astype(np.int64)
    padded[:, 3] = padded[:, 0] + padded[:, 1] + 1
    padded[:, 2] = padded[:, 0] * 20 // padded[:, 3]
    return padded


def _grow(columns, gradient, hessian, shrink, penalty):
    # A shared split per level makes inference a few integer comparisons.
    leaf = np.zeros(len(gradient), dtype=np.int32)
    tests = []
    for depth in range(DEPTH):
        best = -np.inf
        for col, values in enumerate(columns):
            bins = leaf * 128 + values
            shape = (1 << depth) * 128
            g = np.bincount(bins, gradient, minlength=shape).reshape(-1, 128)
            h = np.bincount(bins, hessian, minlength=shape).reshape(-1, 128)
            left_g = np.cumsum(g, axis=1)
            left_h = np.cumsum(h, axis=1)
            right_g = left_g[:, -1:] - left_g
            right_h = left_h[:, -1:] - left_h
            score = (left_g ** 2 / (left_h + penalty) +
                     right_g ** 2 / (right_h + penalty)).sum(axis=0)[:-1]
            cut = int(score.argmax())
            if score[cut] > best:
                best = score[cut]
                split = (col, cut)
        tests.append(split)
        col, cut = split
        leaf = leaf * 2 + (columns[col] > cut)
    g = np.bincount(leaf, gradient, minlength=1 << DEPTH)
    h = np.bincount(leaf, hessian, minlength=1 << DEPTH)
    values = np.rint(SCALE * shrink * g / (h + penalty)).clip(-127, 127)
    return Tree(tuple(tests), tuple(map(int, values)))


def fit(x, y, weights, rounds=64, shrink=.18, penalty=3.0):
    x, y, weights = map(np.asarray, (x, y, weights))
    if (x.ndim != 2 or x.shape[1] != WIDTH or y.shape != (len(x),)
            or weights.shape != y.shape or not np.isfinite(weights).all()
            or not np.issubdtype(x.dtype, np.integer) or np.any(x < 0)
            or np.any(weights <= 0) or set(y) != {0, 1}
            or not 1 <= rounds <= 96 or not 0 < shrink <= 1
            or not 0 < penalty < np.inf):
        raise ValueError("Invalid receipt training data or settings")
    columns = np.ascontiguousarray(x.T.clip(0, 127), dtype=np.int32)
    score = np.zeros(len(y), dtype=np.float64)
    result = []
    for _ in range(rounds):
        probability = 1 / (1 + np.exp(-score / SCALE))
        tree = _grow(columns, weights * (y - probability),
                     weights * probability * (1 - probability), shrink, penalty)
        result.append(tree)
        score += tree.scores(x)
    return result
