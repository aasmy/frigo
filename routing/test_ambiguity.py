import unittest

import numpy as np

from routing.ambiguity import cautious_offer, clauses
from routing.compact import LABELS


class Scores:
    def __init__(self, decline=False, label="stock"):
        self.decline = decline
        self.label = label

    def scores(self, q):
        row = np.zeros(len(LABELS))
        row[LABELS.index(self.label)] = 1
        if q == "it smells wrong" and self.decline:
            row[LABELS.index(self.label)] -= 0.25
            row[LABELS.index("storage")] = 0.125
            row[LABELS.index("other")] = 0.125
        return row


class AmbiguityTest(unittest.TestCase):
    q = "Where is my milk? But it smells wrong."

    def test_segment_whole_clauses_only(self):
        self.assertEqual(clauses(self.q), ["Where is my milk", "it smells wrong"])
        self.assertEqual(clauses("Butter weighs 4.6 g at 12:30."), [])
        self.assertEqual(clauses("Actually, keep 1,200 g of butter instead."),
                         ["keep 1,200 g of butter"])
        self.assertRaises(ValueError, clauses, "?!")

    def test_either_head_can_block_but_cannot_grant(self):
        yes, no = Scores(), Scores(True)
        self.assertEqual(cautious_offer(self.q, yes, yes, unanswered=True), "stock")
        for a, b in [(yes, no), (no, yes), (yes, Scores(label="meal"))]:
            self.assertIsNone(cautious_offer(self.q, a, b, unanswered=True))
        self.assertIsNone(cautious_offer(self.q, None, None, unanswered=False))
        self.assertIsNone(cautious_offer(self.q, None, None, unanswered=1))
