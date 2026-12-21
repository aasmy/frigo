import unittest

import numpy as np

from routing.term_intent import DIM, Glossary, LABELS, proposal, train, vocabulary


class TermIntentTest(unittest.TestCase):
    def setUp(self):
        self.terms = Glossary([
            ("fold", ("fold", "fold in")), ("whisk", ("whisk",)),
            ("saute", ("saute",)), ("boil", ("boil",)),
        ])
        self.row = self.terms.parse

    def test_longest_name_and_subject_order(self):
        q = self.row('Compare “fold in” to sauté')
        self.assertEqual(q.terms, ("fold", "saute"))
        self.assertEqual(q.tokens, ("compare", "@", "to", "@"))
        self.assertEqual(q.phrase, self.row("Compare boil to whisk").phrase)
        for bad in ["", None, "fold again then fold in", "whisked",
                    "fold or whisk or boil", "boil 5 eggs", "mix " * 60]:
            self.assertIsNone(self.row(bad), bad)
        with self.assertRaises(ValueError):
            Glossary([("a", ("fold",)), ("b", ("fold",))])

    def test_high_confidence_cannot_hide_other_topics_or_missing_terms(self):
        rows = [self.row(q) for q in [
            "define boil", "example of whisk", "compare fold to boil", "is whisk safe",
        ]]
        allowed = vocabulary(rows, LABELS)
        self.assertNotIn("safe", allowed)
        for q in ["define fold to boil", "define safe whisk", "define unknown", "fold eggs"]:
            self.assertEqual(proposal(self.row(q), [1, 0, 0, 0], allowed), (None, 0.0))
        self.assertEqual(proposal(rows[0], [1, 0, 0, 0], allowed), ("meaning", 1.0))
        for bad in [[0, 0], [1, 1, 1, 1], [1, np.nan, 0, 0]]:
            with self.assertRaises(ValueError):
                proposal(rows[0], bad, allowed)

    def test_disallow_shared_masks_and_unscaled_features(self):
        rows = [self.row(q) for q in [
            "define boil", "example of whisk", "compare fold to boil",
            "is whisk safe", "define fold",
        ]]
        labels = [*LABELS, "meaning"]
        with self.assertRaises(ValueError):
            train(np.eye(5, DIM), rows, labels, [0, 0, 0, 1, 1])
        with self.assertRaises(ValueError):
            train(np.zeros((5, DIM)), rows, labels, [0, 0, 0, 1, 0])
