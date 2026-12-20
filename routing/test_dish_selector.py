from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import numpy as np

from routing.dish_selector import CLASSES, DIM, DishSelector, evidence


class DishSelectorTest(unittest.TestCase):
    def test_supported_phrasings_require_one_complete_signature(self):
        for question, key in [
            ("pasta with chicken breast and cheese", "creamy-chicken-pasta"),
            ("omelet with spinach", "vegetable-omelette"),
            ("Spinach with eggs and cheese", "vegetable-omelette"),
            ("eggs on bread with avocado", "avocado-egg-toast"),
            ("chicken with onion and carrots", "one-pan-chicken-vegetables"),
            ("tomatoes and spinach tossed with pasta", "tomato-spinach-pasta"),
            ("A bowl of rice and salmon", "salmon-rice-bowl"),
            ("Greek yoghurt topped with sliced apples", "greek-yogurt-breakfast-bowl"),
            ("chicken and avocado over rice", "chicken-avocado-rice-bowl"),
        ]:
            self.assertEqual(evidence(question), "local-" + key, question)

    def test_reject_conflicting_dishes_restrictions_and_actions(self):
        for question in [
            "Chicken and avocado", "carrots with rice", "rice and tofu",
            "Greek yogurt with blueberries", "salmon and rice and chicken",
            "salmon and rice for 3", "salmon and rice for two",
            "quick salmon rice bowl", "roasted salmon and rice",
            "salmon on rice without spinach", "salmon rice bowl in ten minutes",
            "order the chicken and avocado rice bowl", "how much protein in an omelet",
            "allergic to eggs, omelet please", "egg-free omelet", "is this omelet safe",
            "yogurt", None, "omelet" * 40,
        ]:
            self.assertIsNone(evidence(question), question)

    def test_requires_evidence_confidence_and_unanswered_request(self):
        q = "salmon over rice"
        x = np.zeros(DIM)
        w = np.zeros((DIM, len(CLASSES)))
        bias = np.zeros(len(CLASSES))
        self.assertIsNone(DishSelector(w, bias).suggest(q, x, unanswered=True))
        bias[CLASSES.index("local-salmon-rice-bowl")] = 10
        model = DishSelector(w, bias)
        self.assertEqual(model.suggest(q, x, unanswered=True), evidence(q))
        self.assertIsNone(model.suggest(q, x, unanswered=False))
        self.assertIsNone(model.suggest("vegetable omelet", x, unanswered=True))
        self.assertIsNone(model.suggest("salmon rice bowl without oil", x, unanswered=True))
        self.assertRaises(ValueError, model.scores, np.full(DIM, np.nan))

    def test_balanced_fit_and_reload(self):
        x = np.eye(len(CLASSES), DIM)
        model = DishSelector.fit(x, CLASSES)
        self.assertEqual([model.scores(row).argmax() for row in x], list(range(len(x))))
        self.assertRaises(ValueError, DishSelector.fit, x[:-1], CLASSES[:-1])
        with TemporaryDirectory() as folder:
            path = Path(folder) / "head.npz"
            model.save(path)
            self.assertRaises(FileExistsError, model.save, path)
            np.testing.assert_allclose(DishSelector.load(path).scores(x[0]), model.scores(x[0]))
