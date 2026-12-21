import unittest

from routing.reply_transitions import compare


def reply(**fields):
    row = dict(
        id="a", question="How do you prepare it?", group="ask", expected="recipe",
        local=True, quota=0, error=False, thinking=False, blocked=False,
        reply="Try another question", rephrase=True, generic=True, shortcut=None,
        selected="", activeRecipe="", pendingIngredients=None, grams=None,
        safety=None, storage=None, pendingFood=None, stock=False, shopping=False,
        doneness=False, paused=False, tip="",
    )
    return {**row, **fields}


def method(**fields):
    return reply(selected="soup", activeRecipe="soup", reply="Soup instructions",
                 rephrase=False, generic=False, **fields)


class TransitionsTest(unittest.TestCase):
    def test_changed_history_until_the_next_reset(self):
        a = [reply(), reply(), reply(), reply(id="b")]
        b = [method(), reply(), reply(reply="Enter grams"), method(id="b")]
        result = compare(a, b)
        self.assertEqual(result.direct, (0, 3))
        self.assertEqual(result.downstream, (2,))
        self.assertEqual(result.displaced, ())

    def test_protected_replies_and_missing_methods(self):
        for before in [reply(shortcut="nutrition"), reply(safety="allergy"),
                       reply(pendingIngredients=[]), reply(grams=0),
                       reply(stock=True), reply(selected="salad"),
                       reply(pendingFood="apples"), reply(rephrase=False)]:
            self.assertEqual(compare([before], [method()]).displaced, (0,))
        self.assertEqual(compare([reply()], [reply(reply="Other")]).displaced, (0,))

    def test_invalid_rows_fail_even_when_identical(self):
        for bad in [reply(local=False), reply(quota=1), reply(thinking=True),
                    reply(blocked=True), reply(error=True), reply(reply=" ")]:
            with self.assertRaises(ValueError):
                compare([bad], [bad])

    def test_pairing_and_boundaries_are_mandatory(self):
        split = [reply(), reply(id="b"), reply()]
        for a, b in [([], []), (split, split), ([reply()], []),
                     ([reply()], [reply(question="Wrong")]),
                     ([reply()], [reply(id="b")])]:
            with self.assertRaises(ValueError):
                compare(a, b)
