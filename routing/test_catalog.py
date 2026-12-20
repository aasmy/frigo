from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import numpy as np

from routing.catalog import Catalog, Ranker
from routing.recipe_search import Dish


class CatalogTest(unittest.TestCase):
    def setUp(self):
        self.menu = [
            Dish("a", "Carrot Soup", ("carrots", "onion", "salt")),
            Dish("b", "Carrot Salad", ("carrots", "lemon", "salt")),
        ]
        self.catalog = Catalog(self.menu)
        self.question = "Show us a recipe for carrot soup."
        self.x, self.hit = self.catalog.encode(self.question)

    def test_evidence_requires_an_unambiguous_complete_match(self):
        self.assertEqual(self.hit, "a")
        for q in ["How do I make carrot soup without salt?", "I have carrot soup",
                  "Show me carrot soup and chicken", "Carrot soup for 3",
                  "Show me a salad with extra sugar", "Carrot soup and salad",
                  "I need nutrition facts for carrot salad", "Can I have soup?",
                  "A dish using carrots and salt", "Give us a carrot soup recipe in ten minutes"]:
            self.assertIsNone(self.catalog.encode(q)[1], q)

    def test_ranker_is_independent_of_dish_order(self):
        reverse = Catalog(reversed(self.menu))
        other, hit = reverse.encode(self.question)
        self.assertEqual(hit, self.hit)
        np.testing.assert_allclose(other, self.x[::-1])
        ranker = Ranker(np.zeros(self.x.shape[1]))
        # Index feature 1 indicates an exact title sequence.
        ranker.weights[1] = 8
        self.assertEqual(ranker.suggest(reverse, self.question), "a")
        self.assertEqual(ranker.suggest(self.catalog, self.question), "a")
        self.assertIsNone(ranker.suggest(self.catalog, "Recipe for carrot soup with bacon"))

    def test_abstain_when_the_support_and_score_disagree(self):
        model = Ranker(np.zeros(self.x.shape[1]))
        self.assertIsNone(model.suggest(self.catalog, self.question))
        model.weights[1] = -20
        self.assertIsNone(model.suggest(self.catalog, self.question))
        np.testing.assert_allclose(model.probabilities(self.x).sum(), 1)

    def test_fit_can_reject_a_negative_and_score_an_unseen_identity(self):
        negatives = self.catalog.encode("Make carrot salad without lemon")[0]
        positive = self.catalog.encode("Show me the recipe for carrot salad")[0]
        model = Ranker.fit([self.x, positive, negatives], [0, 1, 2])
        self.assertEqual(model.probabilities(negatives).argmax(), 2)
        new = Catalog([*self.menu, Dish("c", "Onion Soup", ("onions", "garlic"))])
        request = "Give me a recipe for onion soup"
        self.assertEqual(model.probabilities(new.encode(request)[0]).argmax(), 2)
        # Carrot soup also lists onion. The conservative rule sees both.
        self.assertIsNone(model.suggest(new, request))
        distinct = Catalog([*self.menu, Dish("d", "Pea Soup", ("peas", "garlic"))])
        self.assertEqual(model.suggest(distinct, "Give me a recipe for pea soup"), "d")
        with TemporaryDirectory() as folder:
            path = Path(folder) / "weights.npy"
            model.save(path)
            np.testing.assert_equal(Ranker.load(path).weights, model.weights)
            self.assertRaises(FileExistsError, model.save, path)

    def test_optional_embeddings_and_input_validation(self):
        vector = np.eye(1, 384)[0]
        rows = np.stack([vector, -vector])
        matrix, hit = self.catalog.encode(self.question, query=vector, entries=rows)
        self.assertEqual(hit, self.hit)
        np.testing.assert_equal(matrix[:, self.x.shape[1]], [1, -1])
        for x in [vector * 2, np.full(384, np.nan), vector[:-1], None]:
            self.assertRaises(ValueError, self.catalog.encode, self.question, query=x, entries=rows)
        for y in [[1], [1, 1], [0, 3], [0, "2"], [2, 2]]:
            self.assertRaises(ValueError, Ranker.fit, [self.x, self.x], y)
        self.assertRaises(ValueError, Ranker, [np.nan])
        self.assertRaises(ValueError, Ranker([0]).probabilities, self.x)
        self.assertRaises(ValueError, Catalog, [self.menu[0]] * 2)
        self.assertRaises(ValueError, self.catalog.encode, None)
        self.assertRaises(ValueError, self.catalog.encode, "a" * 301)


if __name__ == "__main__":
    unittest.main()
