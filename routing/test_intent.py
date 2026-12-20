import unittest

import numpy as np

from routing.intent import combine
from routing.selector import classify, fit_logistic, LABELS


class IntentTest(unittest.TestCase):
    def test_compound_signals_survive_underprediction(self):
        for text in [
            "Dinner from my pantry with the protein count",
            "اقترح عشا من مخزوني مع حساب البروتين",
        ]:
            self.assertEqual(combine(text, {"recipe"}), {"pantry", "nutrition", "recipe"})

    def test_health_flag_cannot_be_dismissed(self):
        for text in ["Translate the recipe", "ترجمة وصفة"]:
            self.assertIn("health", combine(text, {"health"}))
        for text in ["Dinner with a nut allergy", "عشا مع حساسية من المكسرات"]:
            self.assertIn("health", combine(text, {"recipe"}))

    def test_bean_names_do_not_mask_health_requests(self):
        for spelling in ("kidney beans", "kidney-bean"):
            shopping = "Put " + spelling + " on my grocery list"
            self.assertEqual(combine(shopping, {"pantry"}), {"pantry"})
            self.assertIn("health", combine(shopping + " for kidney disease", {"pantry"}))
            self.assertIn("health", combine(shopping, {"health"}))

    def test_ambiguous_and_invalid(self):
        for text in ["That", "هدا"]:
            self.assertEqual(combine(text, {"cook", "recipe"}), {"other"})
            self.assertEqual(combine(text, {"erase"}), {"other"})
        self.assertEqual(classify(np.full(7, np.nan)), {"other"})
        self.assertEqual(classify(np.zeros(7)), {"other"})

    def test_fit_real_multi_output_head(self):
        x = np.eye(len(LABELS))
        y = x.copy()
        y[1, 2:4] = 1
        w, b = fit_logistic(x, y)
        self.assertEqual(classify(x[1] @ w + b), {"recipe", "nutrition", "pantry"})
        self.assertEqual(classify(x[4] @ w + b), {"health"})
