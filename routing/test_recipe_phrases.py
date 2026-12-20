import unittest

from routing.recipe_phrases import Phrases, shared_language
from routing.recipe_search import Dish


class PhraseTest(unittest.TestCase):
    def setUp(self):
        self.rows = [
            dict(label="soup", question="I'd like to make carrot soup with pepper"),
            dict(label="tacos", question="I would like to make tacos with beans"),
            dict(label="other", question="I'd like to make tacos without beans"),
        ]
        self.ids = ("soup", "tacos")
        self.meals = [
            Dish("soup", "Carrot Soup", ("carrots", "black pepper")),
            Dish("tacos", "Bean Tacos", ("black beans", "tortillas")),
        ]
        self.shared = shared_language(self.rows, self.ids)
        self.gate = Phrases(self.meals, self.shared)

    def test_shared_words_depend_only_on_positive_rows(self):
        self.assertEqual(self.shared, set("i would like to make with".split()))
        self.assertRaises(ValueError, shared_language, self.rows[:1], self.ids)
        self.assertRaises(ValueError, shared_language, self.rows, ["soup", "bad"])

    def test_titles_and_products_must_stay_whole(self):
        self.assertTrue(self.gate.supports("I’d like to make bean tacos with black beans.", "tacos"))
        self.assertTrue(self.gate.supports("Make carrot soup with black pepper", "soup"))
        for text in ["Make carrot soup with pepper", "Make carrot soup with black",
                     "Make carrot soup with black pepper oil", "Make black carrot soup pepper",
                     "Make carrot soup without carrots", "Make carrot soup with 3 carrots",
                     "Carrot soup", "Make carrot soup with bean tacos", "Make carrot soup twice"]:
            self.assertFalse(self.gate.supports(text, "soup"), text)
        self.assertFalse(self.gate.supports("Make bean tacos", "soup"))

    def test_ambiguous_or_empty_catalog_fields(self):
        self.assertRaises(ValueError, Phrases, self.meals * 2, self.shared)
        self.assertRaises(ValueError, Phrases, [Dish("bad", "Soup", ("",))], self.shared)
        alt = Dish("alt", "Carrot Soup", ("carrots", "water"))
        gate = Phrases([*self.meals, alt], self.shared)
        self.assertFalse(gate.supports("Make carrot soup", "soup"))


if __name__ == "__main__":
    unittest.main()
