import unittest

import numpy as np

from routing.attribute_intent import decisions, parse, train


class AttributeIntentTest(unittest.TestCase):
    def test_opposite_property_same_request(self):
        target = parse("I want tender scrambled eggs")
        problem = parse("I want tough scrambled eggs")
        self.assertEqual(target.prompt, problem.prompt)
        self.assertNotEqual(target.desired, problem.desired)
        self.assertEqual(target.label("supported"), "seek")
        self.assertEqual(problem.label("supported"), "avoid")
        self.assertEqual(problem.label("reverse"), "seek")
        self.assertEqual(target.label("other"), "other")

    def test_unknown_modifiers_and_amounts(self):
        for text in ("I want fluffy scrambled eggs for my baby", "How much for creamy tomato soup?",
                     "I want 3 plates of bland beans", "Make crispy mash in plastic"):
            self.assertFalse(parse(text).in_scope())
        self.assertIsNone(parse("pasta should be the usual texture"))

    def test_explicit_direction_and_disagreement(self):
        reject, avoid, seek = np.eye(3)
        unsure = [.25, .5, .25]
        request = parse("Help me avoid sticky pasta")
        self.assertTrue(decisions(request, avoid, avoid)["agreement"])
        self.assertTrue(decisions(request, unsure, avoid)["checked"])
        for other in (reject, seek):
            self.assertFalse(decisions(request, other, avoid)["checked"])
        unknown = parse("Help me avoid sticky pasta for my baby")
        self.assertFalse(decisions(unknown, avoid, avoid)["checked"])
        self.assertFalse(any(decisions(None, seek, seek).values()))
        with self.assertRaises(ValueError):
            decisions(request, [np.nan, .9, .1], avoid)

    def test_alignment(self):
        with self.assertRaises(ValueError):
            train([parse("grainy cheese dip")], np.ones((1, 384)), [])
        with self.assertRaises(ValueError):
            train([None], np.ones((1, 384)), ["reverse"])
