"""Offline recipe selection from a question and a retrieved catalog entry."""

import numpy as np


def _unit(rows):
    norm = np.linalg.norm(rows, axis=1, keepdims=True)
    if not np.isfinite(norm).all() or (norm == 0).any():
        raise ValueError("Missing or non-finite segment")
    return rows / norm


def pair_features(states, segments):
    """Pool contextual tokens by segment, never by position or token value."""
    x = np.asarray(states, dtype=np.float32)
    ids = np.asarray(segments)
    if (x.ndim != 3 or min(x.shape) == 0 or ids.shape != x.shape[:2]
            or ids.dtype.kind not in "iu" or not np.isin(ids, [-1, 0, 1]).all()
            or not np.isfinite(x).all()):
        raise ValueError("Expected token states and aligned segment labels")
    # Normalizing the sums gives the same direction as normalizing the means.
    q, dish = (_unit(np.where((ids == i)[..., None], x, 0).sum(1))
               for i in (0, 1))
    bias = np.ones((len(q), 1), dtype=q.dtype)
    return {
        "question": np.column_stack((q, bias)),
        "joint": np.column_stack((q, dish, _unit(q * dish),
                                  _unit(np.abs(q - dish)), bias)),
    }


def encode_pairs(encoder, questions, candidates, batch_size=32):
    """Use the local encoder and its own tokenizer to mark pair boundaries."""
    import torch

    if (not questions or len(questions) != len(candidates)
            or not isinstance(batch_size, int) or batch_size < 1
            or any(not isinstance(s, str) or not s.strip()
                   for group in (questions, candidates) for s in group)):
        raise ValueError("Expected paired questions and recipe descriptions")
    blocks = {}
    with torch.inference_mode():
        for start in range(0, len(questions), batch_size):
            span = slice(start, start + batch_size)
            batch = encoder.tokens(
                ["query: " + q for q in questions[span]],
                ["passage: " + d for d in candidates[span]],
                padding=True, return_tensors="pt", truncation=False,
            )
            if batch.input_ids.shape[1] > 256:
                raise ValueError("Pair too long to encode without losing context")
            segments = [[-1 if s is None else s for s in batch.sequence_ids(i)]
                        for i in range(len(batch.input_ids))]
            states = encoder.model(**batch).last_hidden_state.cpu().numpy()
            for key, rows in pair_features(states, segments).items():
                blocks.setdefault(key, []).append(rows)
    return {k: np.concatenate(v) for k, v in blocks.items()}
