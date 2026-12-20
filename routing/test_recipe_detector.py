from pathlib import Path
import tempfile
import unittest

import numpy as np

from routing.recipe_detector import RecipeDetector, DIM, LABELS, support
from routing.recipe_search import Dish


class RecipeDetectorTest(unittest.TestCase):
    def test_fold_threshold_and_reload(self):
        rows = np.eye(DIM)[:len(LABELS)]
        x = np.vstack([rows, rows])
        y = LABELS * 2
        folds = np.repeat([0, 1], len(LABELS))
        # A negative example deliberately identical to the positive class.
        x[-1] = x[0]
        model, held = RecipeDetector.fit(x, y, folds)
        self.assertEqual(model.threshold, held[-1, 0])
        self.assertGreater(model.threshold, 0.5)
        self.assertFalse(any(held[np.asarray(y) != "method", 0] > model.threshold))
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "scores.npz"
            model.save(path)
            with self.assertRaises(FileExistsError):
                model.save(path)
            loaded = RecipeDetector.load(path)
            for a, b in zip(model.predict(x), loaded.predict(x), strict=True):
                np.testing.assert_array_equal(a, b)
            with self.assertRaises(ValueError):
                loaded.predict(np.zeros_like(x))

    def test_ambiguous_scores_and_corrupt_parameters_fail_closed(self):
        w, b = np.zeros((DIM, len(LABELS))), np.zeros(len(LABELS))
        vote, _ = RecipeDetector(w, b, 0.5).predict(np.eye(DIM)[:1])
        self.assertFalse(vote[0])
        for threshold in (-1, 0.49, 1.01, np.nan):
            with self.assertRaises(ValueError):
                RecipeDetector(w, b, threshold)
        with self.assertRaises(ValueError):
            RecipeDetector(w[:, :-1], b, 0.5)
        with self.assertRaises(ValueError):
            RecipeDetector.fit(np.eye(DIM)[:len(b)], LABELS, np.zeros(len(b)))

    def test_full_products_only_and_no_vocabulary_from_other_tasks(self):
        dishes = [Dish("a", "Hummus", ("sesame tahini", "olive oil")),
                  Dish("b", "Tomato Soup", ("tomatoes", "garlic"))]
        gate = support(dishes, [
            dict(label="method", tokens="help me make @dish with @product".split()),
            dict(label="outside", tokens="store @dish".split()),
        ])
        self.assertTrue(gate.supports("Help me make hummus with sesame tahini", "a"))
        self.assertTrue(gate.supports("Make tomato soup with garlic", "b"))
        for text in ("Make hummus with sesame oil", "Store hummus",
                     "Make hummus with tomatoes", "Make hummus with oil",
                     "Make hummus with tomato soup", "Make hummus with 90g tahini"):
            self.assertFalse(gate.supports(text, "a"), text)
        with self.assertRaises(ValueError):
            support(dishes, [dict(label="method", tokens=["help"])])
