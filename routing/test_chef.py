from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import numpy as np

from routing.chef import Chef, DISHES, candidate, train


class ChefTest(unittest.TestCase):
    def test_ingredients_are_required(self):
        self.assertEqual(candidate("A Greek yoghurt bowl"), "local-greek-yogurt-breakfast-bowl")
        self.assertEqual(candidate("Vegetable omelet"), "local-vegetable-omelette")
        for text in ("toast", "chicken", "rice", "pasta", "something for dinner"):
            self.assertIsNone(candidate(text))

    def test_ambiguity_restrictions_and_amounts(self):
        for text in (
            "salmon and chicken pasta", "avocado toast with no eggs", "omelette without milk",
            "vegetable omelette for a diabetic", "only chicken and pasta", "low-fat chicken pasta",
            "200g salmon and rice", "can an egg allergy allow an omelette", "yogurt and beef",
            "spinach and tomato pasta or creamy chicken pasta",
        ):
            self.assertIsNone(candidate(text), text)

    def test_selector_veto_and_abstention(self):
        labels = [*DISHES, "other"]
        features = np.eye(len(labels), 384)
        with TemporaryDirectory() as folder:
            path = Path(folder) / "recipes.npz"
            np.savez(path, **train(features, labels))
            chef = Chef(lambda _: features[:1], path)
            self.assertEqual(chef.select("Chicken rice with avocado"), labels[0])
            self.assertIsNone(chef.select("Chicken pasta"))
            chef.encoder = lambda _: np.zeros((1, 384))
            self.assertIsNone(chef.select("Chicken rice with avocado"))

    def test_reject_unknown_labels(self):
        with self.assertRaises(ValueError):
            train(np.ones((1, 384)), ["unknown"])
