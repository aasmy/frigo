import unittest

import numpy as np

from routing.cooking_direction import canonical, fit, predict


class CookingDirectionTest(unittest.TestCase):
    def test_keeps_the_operator_when_replacing_the_target(self):
        for q, target in [
            ("keep the scrambled eggs fluffy", "keep the food golden"),
            ("prevent pasta from sticking", "prevent food from soggy"),
            ("avoid soggy mushrooms", "avoid soggy food"),
            ("my cheese dip is never smooth", "my food is never golden"),
            ("do not brown the mushrooms", "do not golden the food"),
        ]:
            self.assertEqual(canonical(q)[1], target)
        self.assertNotEqual(canonical("smooth cheese sauce")[1],
                            canonical("not smooth cheese sauce")[1])

    def test_abstain_on_mixed_incomplete_or_oversize_text(self):
        for text in ("", None, "my sauce is grainy", "I have pasta", "sticky pasta and beans",
                     "fluffy but dry scrambled eggs", "pale mashed potatoes" + "?" * 300):
            self.assertIsNone(canonical(text), text)

    def test_longest_description_has_priority(self):
        self.assertEqual(canonical("soft on top mashed potato topping"), ("mash", "soggy food"))
        self.assertEqual(canonical("Canned beans should be well seasoned"),
                         ("beans", "food should be golden"))

    def test_consensus_requires_every_canonical_vote_and_valid_topic(self):
        def constant(n):
            return np.zeros((384, n)), np.eye(n)[-1] * 20
        heads = dict(raw=constant(3), masked=constant(3), scope=constant(2),
                     words=(np.zeros((1, 3)), np.array([0, 0, 20])))
        x = np.zeros((2, 384))

        def evaluate():
            return [row[-1] for row in predict(["sticky pasta", "plain pasta"], x, x,
                                               ["food"], heads)]
        a, b = evaluate()
        self.assertTrue(a["consensus"])
        self.assertFalse(any(b.values()))
        heads["scope"] = (np.zeros((384, 2)), np.zeros(2))
        self.assertFalse(evaluate()[0]["consensus"])
        del heads["scope"]
        with self.assertRaises(ValueError):
            evaluate()

    def test_reject_unresolved_or_bad_vectors(self):
        x = np.zeros((1, 384))
        with self.assertRaises(ValueError):
            fit(["unknown"], x, x, ["other"])
        with self.assertRaises(ValueError):
            fit(["sticky pasta"], x, x[:, :3], ["supported"])
