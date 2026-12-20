import unittest

import numpy as np

from routing.recipe_search import Dish, Index, fit_ranker, request_terms


class RecipeSearchTest(unittest.TestCase):
    def setUp(self):
        self.a = Dish("a", "Baked salmon", ("Salmon", "Lemon"), "Seafood")
        self.b = Dish("b", "Potato salad", ("Potatoes", "Salmon", "Lemon"))
        self.catalog = Index([self.b, self.a])
        self.weights = np.ones(Index.width)

    def test_requires_full_evidence(self):
        self.assertEqual(self.catalog.search("Find salmon with potatoes", self.weights), ["b"])
        self.assertEqual(self.catalog.search("Salmon with ginger", self.weights), [])
        self.assertEqual(self.catalog.search("Recipe for a", self.weights), [])
        self.assertEqual(self.catalog.search("Salmon", np.zeros(Index.width)), ["a", "b"])

    def test_does_not_answer_other_operations(self):
        for q in ["salmon without lemon", "200g salmon", "low fat salmon", "salmon or potatoes",
                  "calories in salmon", "order salmon", "salmon allergy", "salmon-free salad",
                  "salmon? no lemon", "how many grams of salmon", "salmon" * 50, None]:
            self.assertEqual(self.catalog.search(q, self.weights), [], q)

    def test_pairwise_fit_prefers_the_training_target(self):
        query = request_terms("salmon")
        a = self.catalog.features(query, "a")
        b = self.catalog.features(query, "b")
        for diff, target in [(a - b, "a"), (b - a, "b")]:
            weights = fit_ranker([diff])
            self.assertEqual(self.catalog.search("salmon", weights)[0], target)
            self.assertEqual(self.catalog.search("salmon with ginger", weights), [])

    def test_refuses_invalid_inputs(self):
        for dishes in [[], [self.a, self.a], [Dish("c", "Bread", ())]]:
            with self.assertRaises(ValueError):
                Index(dishes)
        for bad in [np.ones(1), np.full(Index.width, np.nan)]:
            with self.assertRaises(ValueError):
                self.catalog.search("salmon", bad)
            with self.assertRaises(ValueError):
                fit_ranker([bad])
