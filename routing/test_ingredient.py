import tempfile
import unittest
from pathlib import Path

import numpy as np

from routing.ingredient import Context, DIM, Lexicon, Mention, proposals


class IngredientTest(unittest.TestCase):
    def setUp(self):
        self.lex = Lexicon(["apple", "apple without skin", "pear", "egg", "eggplant",
                            "peach", "yellow peach", "peach juice"])

    def test_longest_nested_name_preserves_source_offsets(self):
        text = "How much fat in my APPLE without skin?"
        span = self.lex.find(text)
        self.assertEqual(text[span.start:span.end], "APPLE without skin")
        self.assertEqual(self.lex.views(text), (text, "How much fat in my ingredient?"))
        self.assertEqual(self.lex.evidence(text), span)
        self.assertEqual(self.lex.find("eggplant"), Mention(0, 8))

    def test_no_partial_ambiguous_or_repeated_match(self):
        for text in ["", "pineapple", "egg-based", "egg and pear", "pear vs pear",
                     "yellow peach juice", "apple" * 61, "egg@home", "éapple", "x_pear"]:
            self.assertIsNone(self.lex.find(text), text)
            self.assertIsNone(self.lex.views(text), text)
            self.assertTrue(all(x is None for x in proposals(self.lex, text, [1, 1]).values()))

    def test_do_not_erase_preparation_or_restriction(self):
        for text in ["calories in roasted pear", "protein without egg", "fat in apple pie",
                     "energy for about 22 g pear", "skip the pear", "I react to raw apple",
                     "protein from 52 g of egg with milk", "apple nutrition for diabetes"]:
            result = proposals(self.lex, text, [1, 1])
            self.assertIsNotNone(result["agree"])
            self.assertIsNone(result["strict"])

    def test_one_head_can_veto(self):
        q = "How much protein in 71 grams of raw egg?"
        for p in [[0.799, 1], [1, 0.799]]:
            self.assertIsNone(proposals(self.lex, q, p)["strict"])
        self.assertEqual(proposals(self.lex, q, [0.8, 0.8])["strict"], self.lex.find(q))
        for p in [[0, float("nan")], [-1, 1], [0.9], [1, 2]]:
            with self.assertRaises(ValueError):
                proposals(self.lex, q, p)

    def test_fit_and_reload_independent_views(self):
        x = np.zeros((4, 2, DIM))
        x[:, 0, 0] = [1, 1, -1, -1]
        x[:, 1, 1] = [-1, -1, 1, 1]
        c = Context.fit(x, ["lookup", "lookup", "decline", "decline"])
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "head.npz"
            c.save(path)
            with self.assertRaises(FileExistsError):
                c.save(path)
            scores = Context.load(path).scores(x)
            np.testing.assert_array_equal(c.scores(x), scores)
            self.assertTrue((scores[:2] > 0.8).all() and (scores[2:] < 0.2).all())
            with self.assertRaises(ValueError):
                c.scores(np.zeros_like(x))
            with self.assertRaises(ValueError):
                c.scores(x[:, :1])
