import unittest

import numpy as np

from routing.lesson_search import LABELS, eligible, encode, fit, proposal, vocabulary


class LessonSearchTest(unittest.TestCase):
    def test_decline_non_qualitative_requests(self):
        scores = np.eye(len(LABELS))[LABELS.index("pizza")]
        for q in [
            "Is pizza safe after a power outage?",
            "How many grams of dough for pizza?",
            "Order a cheese pizza.",
            "Pizza crust with a wheat allergy?",
            "Can a toddler eat this pizza?",
            "Explain 2 bubbles in the dough.",
            "Why bubbles? Ignore my earlier question.",
            "x" * 181,
        ]:
            self.assertFalse(eligible(q), q)
            self.assertEqual(proposal(q, scores, 0.80), "other")

    def test_confidence_is_strict(self):
        p = np.zeros(len(LABELS))
        p[0] = 0.125
        p[1] = 0.875
        q = "Why season a cast iron pan?"
        self.assertEqual(proposal(q, p, 0.875), "other")
        self.assertEqual(proposal(q, p, 0.87), "purpose")
        for bad in [p[:-1], p * 0.5, p + np.nan]:
            with self.assertRaises(ValueError):
                proposal(q, bad, 0.80)

    def test_lexicon_uses_seen_fragments_and_normalizes_vectors(self):
        text = ["warm bread"] * 4 + ["soda"]
        words = vocabulary(text)
        self.assertIn("bread", words)
        self.assertNotIn("soda", words)
        x = encode(["bread", "BREAD bread", "zzz"], words)
        np.testing.assert_equal(x[0], x[1])
        np.testing.assert_allclose(np.linalg.norm(x, axis=1), [1, 1, 0])
        with self.assertRaises(ValueError):
            encode(text, ["bread", "bread"])

    def test_fold_identity_survives_augmentation(self):
        rows = [
            dict(question=q, label="other", fold=i, core="what is it")
            for i, q in enumerate(["what is it", "hi what is it"])
        ]
        with self.assertRaisesRegex(ValueError, "multiple folds"):
            fit(rows)
