import unittest

import numpy as np

from routing.lesson_scope import compare, coverage, learn, roots
from routing.lesson_search import LABELS


def vote(label):
    return np.array([float(s == label) for s in LABELS])


class ScopeTest(unittest.TestCase):
    def setUp(self):
        self.rows = [dict(label=s, core=s, question=s+"?") for s in LABELS]
        self.vocab = learn(self.rows)

    def test_hold_out_prefixes_and_distractors(self):
        augmented = [
            dict(label="oven", core="oven", question="using irrelevant glue oven?"),
            dict(label="other", core="advertisement", question="advertisement?"),
        ]
        self.assertEqual(learn(self.rows + augmented), self.vocab)
        with self.assertRaises(ValueError):
            learn(self.rows[:-1])

    def test_distinguish_topic_and_goal(self):
        for lead, strict, relaxed in (("", True, True), ("odd ", False, True),
                                      ("odd unrelated ", False, False)):
            result, extra = compare(lead+"why season cast iron?",
                                    vote("purpose"), vote("purpose"), self.vocab)
            self.assertEqual(result["strict"] == "purpose", strict)
            self.assertEqual(result["relaxed"] == "purpose", relaxed)
            self.assertEqual(extra, sorted(roots(lead)))

    def test_scope_cannot_admit_a_rejected_goal(self):
        for q in ("why season cast iron during a gas leak?",
                  "why season the exposed edge of my cast iron?",
                  "why buy a skillet?"):
            results, extra = compare(q, vote("purpose"), vote("purpose"), self.vocab)
            self.assertIsNone(extra)
            self.assertEqual(results["relaxed"], "other")
        with self.assertRaises(ValueError):
            coverage("a", "other", self.vocab)
