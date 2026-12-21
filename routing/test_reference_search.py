import unittest

import numpy as np

from routing.reference_search import fit, proposal, subject, supported


class ReferenceSearchTest(unittest.TestCase):
    def test_single_title(self):
        self.assertEqual(subject("Ingredients for sourdough bread?"), "sourdough bread")
        self.assertIsNone(subject("Compare bread with pizza dough"))
        self.assertIsNone(subject("Ingredients for breadsticks?"))

    def test_checks_survive_confidence(self):
        for question in (
            "Ingredients for gluten-free pizza dough?",
            "Ingredients in bread without wheat?",
            "What goes into greek salad for a toddler?",
            "What ingredients in tabbouleh are missing?",
            "Ingredients in bread for 2 people?",
            "What goes into bread instead of eggs?",
            "Ingredients for a dinner?",
        ):
            self.assertEqual(proposal(question, [0, 1], .80, checked=True), "other")

    def test_exact_boundary_is_withheld(self):
        query = "Ingredients in bread?"
        self.assertEqual(proposal(query, [.1, .9], .9), "other")
        self.assertEqual(proposal(query, [0, 1], .9, checked=True), "ingredients")
        self.assertTrue(supported("Which ingredients go into deviled eggs?"))

    def test_malformed_predictions(self):
        for values in ([], [1], [0, np.nan], [-1, 2], [.1, .8]):
            with self.assertRaises(ValueError):
                proposal("Ingredients in bread?", values, .8)

    def test_shared_frame(self):
        with self.assertRaisesRegex(ValueError, "Shared"):
            fit([dict(question=q, label="other", core="same", fold=i)
                 for i, q in enumerate(("A", "B"))])
