import unittest

from answer_course import grounded
from kitchen_validation import align, breakdown


class KitchenValidationTests(unittest.TestCase):
    def test_measures_only_aligned_scenarios(self):
        rows = grounded()['validation']
        groups = align(rows + [dict(lang='ar', topic='other')])
        self.assertEqual([len(rows) for rows in groups.values()], [42, 42])
        with self.assertRaisesRegex(ValueError, 'Incomplete'):
            align(rows[:-1])
        with self.assertRaisesRegex(ValueError, 'scenario'):
            align([dict(rows[0], ref=-1), *rows[1:]])

    def test_improving_only_one_language_is_visible(self):
        def values(numbers):
            return [dict(tokens=2, change=x) for x in numbers]
        data = {'en': values([-1, 1, -1, 0]), 'ar': values([-1, -1, 1, 1])}
        stats = breakdown(data, ['a', 'b', 'a', 'b'])
        self.assertEqual(stats['paired'], dict(both=1, english=1, arabic=1, neither=1))
        self.assertEqual(stats['by_topic']['en']['a']['improved'], 2)
        with self.assertRaises(ValueError):
            breakdown(data, ['a'])
