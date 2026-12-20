import unittest

from contrast_panel import distance, examine


class ContrastTests(unittest.TestCase):
    def setUp(self):
        self.rows = ([('fat in A?', 0, [])], ['2 g FDC 111111'], [0])
        self.rules = [
            dict(name='one', action='read', en='Read {name} for {tag}', ar='{name} {tag}'),
            dict(name='one_blocked', action='decline', en='Do not read {name} for {tag}', ar='لا'),
        ]

    def test_word_distance_and_pairs(self):
        self.assertEqual(distance(['b', 'x'], ['b', 'y']), 1)
        self.assertEqual(distance([], ['b', 'y']), 2)
        self.assertEqual(examine(self.rules, self.rows, []),
                         dict(cases=2, unique=2, edit_counts={2: 1}, available=1))

    def test_reject_overlap_misalignment_and_punctuation_only(self):
        with self.assertRaises(ValueError):
            examine(self.rules, self.rows, ['READ fat for A!'])
        for rule in [dict(self.rules[1], name='other'), dict(self.rules[1], en='read {name} for {tag}!'),
                     dict(self.rules[1], en='Actually I need a completely different ingredient.')]:
            with self.assertRaises(ValueError):
                examine([self.rules[0], rule], self.rows, [])
