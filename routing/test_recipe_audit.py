import unittest

from routing.recipe_audit import Turn, compare


class RecipeAuditTest(unittest.TestCase):
    def setUp(self):
        self.reply = dict(local=True, quota=0, selected="", generic=True,
                          rephrase=True, shortcut=None, grams=None, safety=None,
                          storage=None, pendingFood=None, tip="", stock=False,
                          shopping=False, paused=False, doneness=False)

    def test_only_recipe_or_generic_misses_are_candidates(self):
        self.assertTrue(Turn.from_reply("dish", self.reply).can_suggest)
        guide = dict(self.reply, shortcut="meal", generic=False)
        self.assertTrue(Turn.from_reply(None, guide).can_suggest)
        for key, value in dict(safety="urgent", storage="batter", grams=103,
                               pendingFood="rice", stock=True, shopping=True,
                               paused=True, doneness=True, shortcut="nutrition",
                               tip="eggs", selected="soup", rephrase=False,
                               generic=False).items():
            turn = Turn.from_reply(None, self.reply | {key: value})
            self.assertFalse(turn.can_suggest, key)

    def test_wrong_dishes_are_not_counted_as_coverage(self):
        turns = [
            Turn("soup", None, True), Turn("soup", "soup", False),
            Turn("stew", None, True), Turn("salad", None, False),
            Turn(None, None, False), Turn(None, None, True),
        ]
        proposed = ["soup", "pasta", "pasta", "salad", "salad", "cake"]
        self.assertEqual(compare(turns, proposed, fallback=True), dict(
            exact=2, wrong=2, declined=1, withheld=1, added=1, new_errors=2))
        self.assertEqual(compare(turns, proposed, fallback=False), dict(
            exact=2, wrong=4, declined=0, withheld=0, added=2, new_errors=4))

    def test_misaligned_or_metered_results_stop_scoring(self):
        for changes in [dict(local=False), dict(quota=1)]:
            self.assertRaises(ValueError, Turn.from_reply, None, self.reply | changes)
        turns = [Turn(None, None, False)]
        for predictions in [[], [None, None], [" "], [1]]:
            self.assertRaises(ValueError, compare, turns, predictions, fallback=True)


if __name__ == "__main__":
    unittest.main()
