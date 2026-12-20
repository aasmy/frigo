import tempfile
import unittest
from pathlib import Path

import numpy as np

from routing.method_scores import DIM, LABELS, MethodScores, phrasing, thresholds


class MethodScoresTest(unittest.TestCase):
    def setUp(self):
        self.n = len(LABELS)
        self.x = np.eye(self.n, DIM)

    def test_span_order(self):
        self.assertEqual(phrasing(("buy", "@product", "for", "@dish")),
                         "buy this ingredient for this dish")
        self.assertRaises(ValueError, phrasing, ("@dish", "or", "@dish"))

    def test_false_choices_raise_only_the_predicted_class_floor(self):
        scores = np.eye(self.n)
        scores[2, [0, 2]] = [.92, .08]
        scores[1, [0, 1]] = [.85, .15]
        scores[3, [3, 4]] = [.12, .88]
        self.assertEqual(thresholds(scores, LABELS).tolist(),
                         [.92, .5, .5, .5, .88, .5, .5])
        scores[0, 3] = np.nan
        self.assertRaises(ValueError, thresholds, scores, LABELS)

    def test_low_scores_and_exact_boundary_abstain(self):
        w = np.zeros((DIM, self.n))
        b = np.zeros(self.n)
        b[0] = 4
        head = MethodScores(w, b, [.5] * self.n)
        labels, p = head.predict(self.x)
        self.assertEqual(labels, [LABELS[0]] * self.n)
        head.cutoffs[0] = p[0, 0]
        self.assertEqual(head.predict(self.x)[0], [None] * self.n)
        self.assertRaises(ValueError, head.predict, self.x * 4)
        self.assertRaises(ValueError, MethodScores, w, b, [0] * self.n)

    def test_fold_validation_and_persistence(self):
        self.assertRaises(ValueError, MethodScores.fit, self.x, LABELS, [0] * self.n)
        self.assertRaises(ValueError, MethodScores.fit, self.x, LABELS, [0, 1])
        fit, held = MethodScores.fit(
            np.vstack([self.x, self.x]), LABELS * 2, [0] * self.n + [1] * self.n,
        )
        self.assertEqual(held.shape, (2 * self.n, self.n))
        self.assertEqual(held.argmax(axis=1).tolist(), list(range(self.n)) * 2)
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "intent.npz"
            fit.save(path)
            self.assertRaises(FileExistsError, fit.save, path)
            other = MethodScores.load(path)
            self.assertEqual(other.predict(self.x)[0], list(LABELS))
            np.testing.assert_array_equal(other.predict(self.x)[1], fit.predict(self.x)[1])
