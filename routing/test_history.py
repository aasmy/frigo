from pathlib import Path
import tempfile
import unittest

import numpy as np

from routing.dialogue import DIM, LABELS, TopicHead
from routing.history import HistoryGate, fit_gate


class HistoryTests(unittest.TestCase):
    def test_only_selected_turns_use_the_prior_prediction(self):
        n = len(LABELS)
        weights = np.zeros((DIM + n, n))
        weights[DIM + LABELS.index("meal"), LABELS.index("shopping")] = 20
        weights[DIM + LABELS.index("shopping"), LABELS.index("stock")] = 20
        bias = np.zeros(n)
        bias[LABELS.index("meal")] = 1
        head = TopicHead(weights, bias)
        gate = HistoryGate(np.ones(DIM), 0.)
        x = np.zeros((6, DIM))
        x[:, 0] = [1, 1, 0, 1, 1, 1]
        self.assertEqual(gate.replay(head, x, "aaaaab"),
                         ["meal", "shopping", "meal", "shopping", "stock", "meal"])
        with self.assertRaises(ValueError):
            gate.replay(TopicHead(weights[:DIM], bias), x, "aaaaab")
        for cases in ["a", "aaaaabc", ["a"] * 5 + [""]]:
            with self.assertRaises(ValueError):
                gate.replay(head, x, cases)

    def test_balanced_fit_round_trip_and_input_validation(self):
        x = np.zeros((6, DIM))
        x[:, 0] = [-3, -2, -1, 1, -2, -1]
        original = x.copy()
        y = x[:, 0] > 0
        gate = fit_gate(x, y)
        np.testing.assert_array_equal(x, original)
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "history.npz"
            gate.save(path)
            with self.assertRaises(FileExistsError):
                gate.save(path)
            loaded = HistoryGate.load(path)
            self.assertEqual([loaded.accepts(row) for row in x], y.tolist())
        for labels in [[False] * 6, [True] * 6, y[:-1], y.astype(int), y[:, None]]:
            with self.assertRaises(ValueError):
                fit_gate(x, labels)
        for bad in [np.zeros(1), np.full(DIM, np.nan)]:
            with self.assertRaises(ValueError):
                gate.accepts(bad)
            with self.assertRaises(ValueError):
                HistoryGate(bad, 0.)
        with self.assertRaises(ValueError):
            HistoryGate(np.ones(DIM), np.inf)
