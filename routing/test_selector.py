from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import numpy as np

from routing.selector import LABELS, Router, fit, load, save, select


class SelectorTest(unittest.TestCase):
    def test_fit_mixed_intents_and_roundtrip(self):
        single = np.eye(len(LABELS))
        x = np.pad(single, [(0, 0), (0, 384 - len(LABELS))])
        y = single.copy()
        y[0, 2] = 1
        with TemporaryDirectory() as temp:
            path = Path(temp) / "head.npz"
            save(path, *fit(x, y))
            w, b = load(path)
            self.assertEqual(select(x[0] @ w + b), {"cook", "nutrition"})
            self.assertEqual(select(x[5] @ w + b), {"vision"})
            with self.assertRaises(FileExistsError):
                save(path, w, b)

    def test_abstain_when_ambiguous_or_invalid(self):
        for values in [np.zeros(7), np.ones(7), np.ones(8), np.full(7, np.nan)]:
            self.assertEqual(select(values), {"other"})
        router = Router.__new__(Router)
        for prompt in ("", " ", None, "س" * 1501, "a" * 1501):
            self.assertEqual(router.route(prompt), {"other"})

    def test_invalid_training_sets(self):
        for labels in [np.ones((7, 3)), np.zeros((7, 7)), np.eye(7) * 2]:
            with self.assertRaises(ValueError):
                fit(np.eye(7), labels)

    def test_reject_bad_shape_or_nonfinite_parameters(self):
        with TemporaryDirectory() as temp:
            for i, shape in enumerate([(32, 7), (384, 7)]):
                path = Path(temp) / f"bad-{i}.npz"
                save(path, np.ones(shape), np.full(7, np.nan if i else 1.))
                with self.assertRaises(ValueError):
                    load(path)
