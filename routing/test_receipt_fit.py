import base64
import unittest
import zlib

import numpy as np

from routing.receipt_fit import WIDTH, Tree, fit, pack


class ReceiptFitTest(unittest.TestCase):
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
