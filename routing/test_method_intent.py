import tempfile
import unittest
from pathlib import Path

import numpy as np

from routing.method_intent import Intent, LABELS, Subjects
from routing.recipe_search import Dish


class MethodIntentTest(unittest.TestCase):
    def setUp(self):
        self.soup = Dish("s", "Tomato Soup", ("tomatoes", "olive oil", "oil"))
        self.subjects = Subjects([self.soup, Dish("t", "Toast", ("bread",))])
        self.samples = [((word, "@dish"), word) for word in LABELS]

    def test_task_words_and_product_order_survive(self):
        self.assertEqual(
            self.subjects.mask("Do I have olive oil to make tomato soup?"),
            ("s", ("do", "i", "have", "@product", "to", "make", "@dish")),
        )
        self.assertEqual(
            self.subjects.mask("Make tomato soup with garlic oil."),
            ("s", ("make", "@dish", "with", "garlic", "@product")),
        )
        self.assertEqual(
            self.subjects.mask("What to serve with tomato soup?"),
            ("s", ("what", "to", "serve", "with", "@dish")),
        )

    def test_unknown_and_ambiguous_names_abstain(self):
        for q in ["Soup", "Tomato soup and toast", "Toast or toast", None,
                  "Toast for 3", "Cook toast " * 20, "Toast @dish"]:
            self.assertIsNone(self.subjects.mask(q))
        twins = Subjects([self.soup, Dish("b", "Tomato Soup", ("tomatoes",))])
        self.assertIsNone(twins.mask("Prepare tomato soup"))
        self.assertRaises(ValueError, Subjects, [self.soup, self.soup])

    def test_alignment_and_ambiguity(self):
        self.assertRaises(ValueError, Intent.fit, self.samples[:-1])
        self.assertRaises(ValueError, Intent.fit, self.samples + [(self.samples[0][0], "pantry")])
        self.assertRaises(ValueError, Intent.fit, self.samples, penalty=0)
        self.assertRaises(ValueError, Intent, ["a"], np.ones((1, 2)))
        self.assertRaises(ValueError, Intent, ["a"], np.full((1, len(LABELS)), np.nan))
        head = Intent(["^"], np.zeros((1, len(LABELS))))
        self.assertIsNone(head.classify(("show", "@dish")))
        self.assertRaises(ValueError, head.classify, ("show", "dish"))

    def test_fit_duplicate_masks_and_round_trip(self):
        model = Intent.fit(self.samples * 2, penalty=0.01)
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "intent.npz"
            model.save(path)
            self.assertRaises(FileExistsError, model.save, path)
            saved = Intent.load(path)
            for tokens, label in self.samples:
                self.assertEqual(saved.classify(tokens), label)
                np.testing.assert_array_equal(model.scores(tokens), saved.scores(tokens))
