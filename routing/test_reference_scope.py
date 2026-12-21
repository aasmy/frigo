import unittest

from routing.reference_scope import reference_title


class ReferenceScopeTest(unittest.TestCase):
    def test_verified_title_only(self):
        self.assertEqual(reference_title("Which ingredients go into pizza dough?", [0, 1]),
                         "pizza dough")
        self.assertIsNone(reference_title("Which ingredients go into pizza dough?", [.2, .8]))

    def test_new_task_and_diet(self):
        for modifier in ("packaged", "low fat", "plant based", "leftover", "extra thick"):
            self.assertIsNone(reference_title(f"What ingredients go into {modifier} bread?", [0, 1]))

    def test_question_about_the_product(self):
        for item in ("what does the label for bread say",
                     "what ingredients in pizza dough are expensive",
                     "what equipment do we need for Greek salad",
                     "what should I mix with leftover bread"):
            self.assertIsNone(reference_title(item, [0, 1]))
