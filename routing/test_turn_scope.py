import unittest

from routing.turn_scope import ACTIONS, profiles
from routing.turn_owner import restrict, variants


class TurnScopeTests(unittest.TestCase):
    def setUp(self):
        self.known = profiles([dict(label=k, question=q)
                               for k, q in ACTIONS.items()])

    def test_only_supported_terms_for_this_action(self):
        self.assertEqual(restrict("show me the steps", "method", self.known), "method")
        self.assertEqual(restrict("show me the steps in reverse", "method", self.known), "other")
        self.assertEqual(restrict("is it on my shopping list", "method", self.known), "other")
        self.assertEqual(restrict("check your preferences", "preferences", self.known), "other")
        with self.assertRaises(ValueError):
            profiles([])
        with self.assertRaises(ValueError):
            restrict("change this", "write", self.known)

    def test_either_does_not_break_ties(self):
        for tag in ("missing", "available"):
            self.known[tag] += ["buy", "kitchen"]
        a, b = [0, 0, 0, 1, 0, 0, 0], [0, 0, 0, 0, 1, 0, 0]
        v = variants("buy for the kitchen", a, b, self.known)
        self.assertEqual(v["checked"], "missing")
        self.assertEqual(v["either"], "other")
        self.assertEqual(v["both"], "other")

    def test_read_only(self):
        p = [0, 0, 0, 0, 0, 1, 0]
        v = variants("add the ingredients to my shopping list", p, p, self.known)
        self.assertEqual(set(v.values()), {"other"})
