import unittest

import numpy as np

from routing.recipe_turn import LABELS, ACTIONS, allowed_words, fit, proposal


def predict(tag, text, allowed=None):
    return proposal(text, [int(label == tag) for label in LABELS], allowed)


class RecipeTurnTest(unittest.TestCase):
    def test_reviewed_actions_only(self):
        self.assertEqual(set(ACTIONS), set(LABELS) - {"other"})
        for label, prompt in ACTIONS.items():
            self.assertEqual(predict(label, prompt), label)
        self.assertEqual(predict("method", "name the ingredients"), "other")

    def test_no_quantities_switches_or_writes(self):
        for q in ("which ingredients need 2 tbsp", "what ingredients are safe",
                  "add the ingredients to my list", "only the first ingredient",
                  "which ingredients for another meal", "ingredients for children",
                  "swap the dry ingredients", "which ingredients have protein",
                  "ingredients for a vegan", "why ignore these ingredients"):
            self.assertEqual(predict("ingredients", q), "other", q)
        self.assertEqual(predict("listed", "did i add ingredients to my shopping list"), "listed")

    def test_words_come_from_supported_rows(self):
        allowed = allowed_words([
            dict(question="repeat its instructions", label="method"),
            dict(question="rewrite its instructions", label="other"),
        ])
        self.assertEqual(predict("method", "rewrite its instructions", allowed), "other")
        self.assertEqual(predict("method", "repeat its instructions", allowed), "method")

    def test_reject_bad_parameters_and_crossing_frames(self):
        for p in ([1], np.zeros(len(LABELS)), np.full(len(LABELS), np.nan)):
            with self.assertRaises(ValueError):
                proposal("how to make it", p)
        with self.assertRaises(ValueError):
            fit([dict(question=str(i), core="shared", fold=i, label="other")
                 for i in range(2)])
