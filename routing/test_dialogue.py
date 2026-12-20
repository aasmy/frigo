from pathlib import Path
import tempfile
import unittest

import numpy as np

from routing.dialogue import DIM, LABELS, TopicHead, fit


class TopicComparisonTests(unittest.TestCase):
    def test_predicted_history_never_crosses_conversations(self):
        n = len(LABELS)
        weights = np.zeros((DIM + n, n))
        weights[0, LABELS.index("meal")] = 3
        weights[DIM + LABELS.index("meal"), LABELS.index("shopping")] = 20
        head = TopicHead(weights, np.array([0] * (n - 1) + [1]))
        x = np.zeros((4, DIM))
        x[0, 0] = x[2, 0] = 1
        self.assertEqual(head.replay(x, ["a", "a", "b", "c"]),
                         ["meal", "shopping", "meal", "other"])
        for cases in [["a"], ["a", "a", "", "b"]]:
            with self.assertRaises(ValueError):
                head.replay(x, cases)

    def test_both_heads_round_trip_and_never_replace_a_previous_fit(self):
        x = np.eye(len(LABELS), DIM)
        original = x.copy()
        with tempfile.TemporaryDirectory() as folder:
            for use_state in (False, True):
                head = fit(x, [None] * len(x), LABELS, contextual=use_state)
                path = Path(folder) / f"{use_state}.npz"
                head.save(path)
                with self.assertRaises(FileExistsError):
                    head.save(path)
                restored = TopicHead.load(path)
                self.assertEqual(restored.contextual, use_state)
                self.assertEqual(restored.replay(x, range(1, len(x) + 1)), list(LABELS))
                np.testing.assert_array_equal(x, original)

    def test_invalid_input_cannot_route_or_fit(self):
        n = len(LABELS)
        with self.assertRaises(ValueError):
            TopicHead(np.zeros((DIM, n)), np.full(n, float("nan")))
        valid = TopicHead(np.zeros((DIM, n)), np.zeros(n))
        with self.assertRaises(ValueError):
            valid.predict(np.full(DIM, float("inf")))
        with self.assertRaises(ValueError):
            fit(np.zeros((2, DIM)), [None, None], ["meal", "stock"], contextual=True)
