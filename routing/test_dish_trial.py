from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import numpy as np

from routing.dish_selector import CLASSES, DIM, DishSelector
from routing.dish_trial import RecipeScreen, expanded_evidence, suggest


class RecipeTrialTest(unittest.TestCase):
    def setUp(self):
        self.q = "I'm in the mood for an omelet with cheese"
        self.dish = "local-vegetable-omelette"
        self.x = np.zeros(DIM)
        self.w = np.zeros((DIM, 2))
        self.screen = RecipeScreen(self.w, [0, 2])
        bias = np.zeros(len(CLASSES))
        bias[CLASSES.index(self.dish)] = 6
        self.selector = DishSelector(np.zeros((DIM, len(CLASSES))), bias)

    def test_request_wording_preserves_the_dish(self):
        for request in [
            "Would you mind showing me the full recipe for a vegetable omelet?",
            "Help us make a spinach omelette from scratch",
            "Could you teach me how to make a folded omelette?",
            "Can I see the omelette made with tomatoes?",
            "Any chance of getting the omelette recipe?",
        ]:
            self.assertEqual(expanded_evidence(request), self.dish)

    def test_reject_even_with_strong_scores(self):
        for request in [
            "I am in the mood for an omelet with no eggs", "Omelet with kale",
            "Help me make a vegan egg and avocado toast", "Omelette for 2",
            "Show me an omelette for four", "Omelet after lunch",
            "Do I have a vegetable omelet", "Can you share my omelette",
            "Would you mind ordering an omelet?", "I am out of eggs for my omelette",
            "How much cheese do I use in an omelet?", "omelette in five minutes",
            "Omelet with egg allergy", "Omelette under 50 calories", None,
            "I have an omelette", "omelette" + " " * 200,
        ]:
            self.assertIsNone(expanded_evidence(request), request)
            self.assertIsNone(suggest(request, self.x, self.selector,
                                      self.screen, unanswered=True), request)

    def test_requires_permission_and_agreement(self):
        for flag in (1, False, None, "yes"):
            self.assertIsNone(suggest(self.q, None, None, None, unanswered=flag))
        self.assertEqual(suggest(self.q, self.x, self.selector,
                                 self.screen, unanswered=True), self.dish)
        self.assertIsNone(suggest("salmon over rice", self.x, self.selector,
                                  self.screen, unanswered=True))
        self.assertIsNone(suggest(self.q, self.x, self.selector,
                                  RecipeScreen(self.w, [0, 1]), unanswered=True))
        self.selector.bias[:] = 0
        self.assertIsNone(suggest(self.q, self.x, self.selector, self.screen,
                                  unanswered=True))

    def test_request_scores_and_invalid_parameters(self):
        self.assertAlmostEqual(self.screen.probability(self.x), 1 / (1 + np.exp(-2)))
        self.assertRaises(ValueError, self.screen.probability, np.full(DIM, np.nan))
        self.assertRaises(ValueError, RecipeScreen, self.w, [np.inf, 0])
        self.assertRaises(ValueError, RecipeScreen, self.w.T, [0, 0])
        with TemporaryDirectory() as folder:
            path = Path(folder) / "screen.npz"
            np.savez(path, weights=self.w, bias=[0, 2], labels=["recipe", "decline"])
            self.assertRaises(ValueError, RecipeScreen.load, path)
