from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import numpy as np

from routing.chef import Chef, DISHES, Eligibility, candidate, train


class ChefTest(unittest.TestCase):
    def test_positive_contractions_do_not_erase_conditions(self):
        for prefix in ("I'm craving", "We’re looking for", "We'd love", "I’d like"):
            self.assertEqual(candidate(prefix + " chicken pasta"), "local-creamy-chicken-pasta")
            for condition in (" if it's dairy free", " but don't use cream",
                              " for an allergy", " without any cheese", " under 400 kcal"):
                self.assertIsNone(candidate(prefix + " chicken pasta" + condition))
        for prefix in ("I wouldn't like", "I'm not craving", "We'd skip", "I’d avoid"):
            self.assertIsNone(candidate(prefix + " chicken pasta"))

    def test_close_call_needs_two_matching_predictions(self):
        labels = [*DISHES, "other"]
        features = np.eye(len(labels), 384)
        close = 0.53 * features[1] + 0.47 * features[-1]
        prompt = "We'd love a chicken pasta recipe for dinner!"
        with TemporaryDirectory() as folder:
            path = Path(folder) / "recipes.npz"
            np.savez(path, **train(features, labels))
            for second, expected in [(features[1], labels[1]), (features[0], None),
                                     (close, None), (features[-1], None)]:
                seen = []

                def encode(texts):
                    seen.extend(texts)
                    return [close if len(seen) == 1 else second]

                chef = Chef(encode, path)
                self.assertEqual(chef.select(prompt), expected)
                self.assertEqual(seen, [prompt, "chicken pasta recipe"])
                self.assertIsNone(chef.select(prompt + " Without cream."))
                self.assertEqual(len(seen), 2)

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

    def test_second_classifier_only_has_veto_power(self):
        labels = [*DISHES, "other"]
        features = np.eye(len(labels), 384)
        with TemporaryDirectory() as folder:
            path = Path(folder) / "recipes.npz"
            np.savez(path, **train(features, labels))
            for value in [-1., 1.]:
                f = Path(folder) / f"filter-{value}.npz"
                np.savez(f, weights=np.zeros(384), bias=value)
                chef = Chef(lambda _: features[:1], path, Eligibility(f))
                for prompt in ("I am looking for chicken avocado rice",
                               "Share a chicken avocado rice recipe"):
                    self.assertEqual(chef.select(prompt), labels[0] if value > 0 else None)
                self.assertIsNone(chef.select("Chicken avocado rice but hold the chicken"))
                self.assertIsNone(chef.select("Salmon rice recipe"))

    def test_reject_bad_filter(self):
        with TemporaryDirectory() as folder:
            path = Path(folder) / "filter.npz"
            np.savez(path, weights=np.zeros(384), bias=np.nan)
            with self.assertRaises(ValueError):
                Eligibility(path)
