import unittest

from routing.paired_method import fit


class PairedMethodTest(unittest.TestCase):
    def setUp(self):
        self.pairs = [
            (("teach", "me", "to", verb, "@dish"),
             ("teach", "you", "to", verb, "@dish"))
            for verb in ("make", "cook", "prepare", "assemble")
        ]
        self.rows = [(t, j == 0, i % 2)
                     for i, pair in enumerate(self.pairs)
                     for j, t in enumerate(pair)]

    def test_rejects_leakage_and_invalid_direction(self):
        a, b = self.pairs[0]
        for invalid in ([], [(b, a)], [(a, self.pairs[1][1])],
                        [(a, b), (a, b)], [(a, ("bad",))]):
            with self.assertRaises(ValueError):
                fit(self.rows, invalid)

    def test_holds_back_both_sides_and_ranks_the_request_first(self):
        model, held = fit(self.rows, self.pairs)
        self.assertEqual(set(held), {r[0] for r in self.rows})
        for a, b in self.pairs:
            self.assertGreater(model.score(a), model.score(b))
            self.assertGreater(held[a][0], held[b][0])
            self.assertFalse(held[a][1])  # The verb never appeared in this fold.
            self.assertFalse(model.accepts(b))
        self.assertGreaterEqual(model.threshold, 0.8)
