import unittest

from routing.recipe_search import Dish
from routing.recipe_verifier import Search


class RequestVerificationTest(unittest.TestCase):
    def setUp(self):
        self.menu = [
            Dish("a", "Carrot Soup", ("carrots", "celery", "salt")),
            Dish("b", "Carrot Salad", ("carrots", "lemon", "oil")),
        ]
        self.search = Search(self.menu)

    def test_mask_preserves_unknown_terms(self):
        p = self.search.propose("Make carrot soup without celery and add ginger")
        self.assertEqual(p.dish, "a")
        self.assertEqual(p.masked, "make item item without item and add ginger")
        self.assertFalse(p.supported)
        self.assertEqual(p.verify(0.99, require_support=False), "a")
        self.assertIsNone(p.verify(0.99, require_support=True))

    def test_accepted_id_needs_support_and_confidence(self):
        p = self.search.propose("Can you show us the recipe for carrot salad?")
        self.assertTrue(p.supported)
        self.assertEqual(p.verify(0.8, require_support=True), "b")
        self.assertIsNone(p.verify(0.79, require_support=True))
        for value in [float("nan"), float("inf"), 1.1, -0.1]:
            self.assertRaises(ValueError, p.verify, value, require_support=True)

    def test_reject_extras_and_non_recipe_tasks(self):
        for q in ["How many calories in a carrot salad?", "Give me carrot soup for two",
                  "Can we make carrot soup but skip the celery?",
                  "Find a recipe for carrot salad with extra cheese",
                  "Order a carrot salad", "I have carrot soup",
                  "Carrot soup for 12", "How do I cook carrot soup in 2 minutes?",
                  "Make a carrot soup that is oil-free", "Show me soup"]:
            p = self.search.propose(q)
            self.assertIsNone(p.verify(1, require_support=True), q)

    def test_tied_entries_never_receive_a_guarded_proposal(self):
        duplicate = Dish("duplicate", self.menu[0].title, self.menu[0].ingredients)
        p = Search([*self.menu, duplicate]).propose("Can I make carrot soup?")
        self.assertFalse(p.supported)
        self.assertIsNone(p.verify(1, require_support=True))

    def test_invalid_question(self):
        for q in [None, "", "a" * 301]:
            self.assertRaises(ValueError, self.search.propose, q)


if __name__ == "__main__":
    unittest.main()
