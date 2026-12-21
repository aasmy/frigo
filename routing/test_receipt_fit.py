import base64
import unittest
import zlib

import numpy as np

from routing.receipt_fit import (
    WIDTH, Tree, fit, merchant_folds, merchant_weights, pack, pad_layout,
)


class ReceiptFitTest(unittest.TestCase):
    def test_shift_padding_changes_only_document_position(self):
        rows = np.full((3, WIDTH), 7, dtype=np.uint8)
        rows[:, :4] = [[0, 1, 0, 2], [1, 0, 10, 2], [0, 0, 0, 1]]
        shifted = pad_layout(rows, [2, 2, 0], [1, 1, 300])
        np.testing.assert_array_equal(shifted[:, :4], [
            [2, 2, 8, 5], [3, 1, 12, 5], [0, 300, 0, 301],
        ])
        np.testing.assert_array_equal(shifted[:, 4:], rows[:, 4:])
        self.assertEqual(rows[1, 0], 1)
        for bad in (-1, 1.5, [1, 2], 513):
            with self.assertRaises(ValueError):
                pad_layout(rows, bad, 0)
        rows[0, 3] = 0
        with self.assertRaises(ValueError):
            pad_layout(rows, 0, 0)

    def test_all_rows_in_a_store_stay_together_after_reordering(self):
        groups = ["north", "south", "east", "south", "north", "north"]
        folds = merchant_folds(groups, 3)
        self.assertEqual(len(set(folds)), 3)
        for name in set(groups):
            self.assertEqual(len(set(folds[np.array(groups) == name])), 1)
        np.testing.assert_array_equal(merchant_folds(groups[::-1], 3), folds[::-1])
        with self.assertRaises(ValueError):
            merchant_folds(["store"] * 5)

    def test_reweighting_preserves_total_weight_and_within_store_ratios(self):
        weights = np.array([1, .5, 1, 1, 1])
        result = merchant_weights(["a", "a", "a", "a", "b"], weights)
        self.assertAlmostEqual(result.sum(), weights.sum())
        self.assertAlmostEqual(result[0], 2 * result[1])
        self.assertAlmostEqual(result[4], 2 * result[0])
        with self.assertRaises(ValueError):
            merchant_weights(["a"], [np.nan])

    def test_layout_transfers_across_absolute_lengths(self):
        x = np.zeros((40, WIDTH), dtype=int)
        x[20:, 10] = 1
        x[:, 4] = np.arange(40) % 20
        y = x[:, 10].copy()
        trees = fit(x, y, np.ones(40), rounds=8)
        x[:, 4] = 400
        x[20:, 10] = 2
        score = sum(tree.scores(x) for tree in trees)
        np.testing.assert_array_equal(score > 0, y)

    def test_binary_layout_and_signed_leaves(self):
        tree = Tree(((10, 0),) * 4, (-100,) * 8 + (100,) * 8)
        blob = base64.b64decode(pack([tree], -384))
        self.assertEqual(blob[:7], bytes([1, 34, 1, 128, 254, 10, 0]))
        self.assertEqual(blob[13], 156)
        self.assertEqual(blob[28], 100)
        self.assertEqual(zlib.crc32(blob[:-4]), int.from_bytes(blob[-4:], 'little'))

    def test_bad_training_rows_and_payloads(self):
        for labels in ([1, 1], [0, 2], [0]):
            with self.assertRaises(ValueError):
                fit(np.zeros((2, WIDTH), dtype=int), labels, [1, 1])
        with self.assertRaises(ValueError):
            pack([Tree(((WIDTH, 0),) * 4, (0,) * 16)], -384)
        with self.assertRaises(ValueError):
            pack([], -384)
