import unittest

from routing.method_intent import Subjects
from routing.recipe_request import asks_for_method
from routing.recipe_search import Dish


class RecipeRequestTest(unittest.TestCase):
    def setUp(self):
        self.subjects = Subjects([
            Dish("a", "Omelette", ("spinach", "butter", "eggs")),
            Dish("b", "Toast", ("bread", "olive oil")),
        ])

    def check(self, yes, questions):
        for text in questions:
            with self.subTest(text=text):
                _, tokens = self.subjects.mask(text)
                self.assertEqual(asks_for_method(tokens), yes)

    def test_instructions_and_complete_product_phrases(self):
        self.check(True, [
            "Please explain how to prepare omelette with spinach and butter.",
            "I would love it if you could tell me how to make omelette.",
            "What are the steps you take when you make toast?",
            "Where should I start if I want to cook omelette?",
            "Can I have a recipe for toast using olive oil?",
            "Give me step by step instructions for toast.",
        ])

    def test_wrong_direction_and_other_tasks(self):
        self.check(False, [
            "I know how to prepare omelette with spinach.",
            "I will teach you to make toast.",
            "Can I tell you how to cook omelette?",
            "Would you like to learn how I make toast?",
            "Could I show a beginner my recipe for toast?",
            "Would you show somebody how to make toast?",
            "I have already made an omelette.",
            "Tell me what time to start cooking omelette.",
            "Please show me how to make omelette with spinach butter.",
            "What do I need to buy to make toast?",
            "How can I cook omelette if my eggs smell bad?",
        ])
        for tokens in ((), ("make", "it"), ("make", "@dish", "and", "@dish")):
            self.assertFalse(asks_for_method(tokens))
