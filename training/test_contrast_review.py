import unittest
from decimal import Decimal

from contrast_review import pairs, restored_stats
from dialogues import SYSTEM
from field_selector import parse
from record_lookup import lookup, resolve


class ContrastReviewTests(unittest.TestCase):
    def test_statistics_round_trip(self):
        self.assertEqual(restored_stats({'cases': 2, 'edit_counts': {'1': 1}}),
                         {'cases': 2, 'edit_counts': {1: 1}})

    def test_credit_requires_both_sides(self):
        items = [('q', 0, []), ('q2', 1, [])]
        rows = [dict(group=k, index=i, target=t) for k, targets in
                [('one', [2, 4]), ('one_blocked', [4, 4])] for i, t in enumerate(targets)]
        for choices, credit, repeated in [([2, 4, 4, 4], 1, 0), ([2, 4, 2, 4], 0, 1),
                                           ([4, 4, 4, 4], 0, 0), ([0, 4, 4, 4], 0, 0)]:
            score = pairs(rows, items, choices)['all']
            self.assertEqual(score, dict(visible_pairs=1, both_right=credit,
                                         copied_across_change=repeated))

    def test_scope_and_units(self):
        self.assertEqual(resolve('شو قيمة الألياف من ب؟', 1), ('ب', '1079'))
        self.assertEqual(resolve('Give me carbs for row A, please.', 0), ('A', '1005'))
        for q in ['Protein for B except fat', 'no protein for A', 'A: fat or protein',
                  'Give me protein for A in mg', 'A and B fat', 'fat in B per 10 g']:
            self.assertIsNone(resolve(q, 0))
        for q in ['ما بدي بروتين من ب', 'قديش بروتين من أ و ب؟', 'دهون من ب لكل ١٥٠ غ؟']:
            self.assertIsNone(resolve(q, 1))

    def test_cross_check_title_tag_and_quantity(self):
        content = SYSTEM+'\nUSDA per 100 g\nA | One | FDC 123456 | protein 0 g | fat 1 g'
        content += '\nB | Two | FDC 123457 | protein 5 g | fat 2 g'
        context = dict(role='system', content=content)
        item = parse([context, dict(role='user', content='unused')])
        facts = {(123456, '1003'): Decimal('0')}
        names = {123456: ('One', '9'), 123457: ('Two', '9')}
        def choose(q):
            return lookup(q, item, context, names, facts)
        self.assertEqual(choose('Read protein for A'), 0)
        self.assertEqual(choose('Read protein for B'), 4)
        self.assertEqual(choose('Carbs in A'), 4)
        facts[(123456, '1003')] = Decimal('1')
        self.assertEqual(choose('Read protein for A'), 4)
