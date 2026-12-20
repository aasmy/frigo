import tempfile
import unittest
from pathlib import Path

import numpy as np

from routing.ingredient import Lexicon
from routing.paired_context import DIM, Ranker, veto


class PairedTest(unittest.TestCase):
    def setUp(self):
        self.names = Lexicon(["ginger", "lemon peel", "tomato", "apple"])
        self.x = np.zeros((4, DIM))
        self.x[:, 0] = [1, -1, 1, -1]
        self.y = ["lookup", "decline", "lookup", "decline"]

    def test_only_veto_using_complete_context(self):
        for text in ["Calories in raw apple?", "How much protein in my 85 g of tomato?",
                     "I weighed 23g of lemon peel, what is the sodium?"]:
            self.assertFalse(veto(self.names, text), text)
        for text in ["Energy from 18g of ginger or 22g?", "Nutrition in apple sauce",
                     "How much fat is in my tomato and ginger?", "22.1 g of apple",
                     "Carbs for about 15g of apple", "Energy in -15 g tomato",
                     "I react to apple, what about protein?", "carbs in my tomato soup",
                     "Energy in 42g of tomato with 28g", "Fat from 02g of ginger",
                     "How much ginger is good for my kidneys?", "macros from @"]:
            self.assertTrue(veto(self.names, text), text)

    def test_disjoint_ordered_pairs(self):
        for pairs in [[], [0, 1], [[1, 2]], [[0, 3], [2, 3]], [[0, -1]],
                      [[0, 4]], [[0, 0]], [[0.0, 1.0]]]:
            with self.assertRaises(ValueError):
                Ranker.fit(self.x, self.y, pairs)

    def test_fit_reload_and_order(self):
        model = Ranker.fit(self.x, self.y, [[0, 1], [2, 3]])
        scores = model.scores(self.x)
        self.assertTrue((scores[::2] > scores[1::2]).all())
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "pair.npz"
            model.save(path)
            with self.assertRaises(FileExistsError):
                model.save(path)
            np.testing.assert_array_equal(Ranker.load(path).scores(self.x), scores)

    def test_bad_input_is_not_a_prediction(self):
        model = Ranker(np.ones(DIM), 0.0)
        for x in [np.zeros_like(self.x), self.x[:, :4], self.x[0], self.x * np.nan]:
            with self.assertRaises(ValueError):
                model.scores(x)
        with self.assertRaises(ValueError):
            Ranker(np.ones(DIM), np.nan)
