from collections import Counter
import random
import unittest

from measurement_cards import ABSENT, NAMES, generate, make_pair


class MeasurementCards(unittest.TestCase):
    def setUp(self):
        self.foods = [dict(id=123000+i, title=f'Sample {i}', values={k: str(i) for k in NAMES})
                      for i in range(32)]

    def test_balanced_and_deterministic(self):
        rows = list(generate(self.foods, 5))
        self.assertEqual(list(generate(self.foods[::-1], 5)), rows)
        self.assertEqual(len(rows), 128)
        counts = Counter((r['lang'], r['nutrient'], r['position'], r['hidden']) for r in rows)
        self.assertEqual(len(counts), 32)
        self.assertEqual(set(counts.values()), {4})

    def test_one_field_changes_and_zero_is_preserved(self):
        rows = list(make_pair(self.foods[0], self.foods[1], '1003', 1, 0, random.Random(0)))
        for ar in range(2):
            shown, hidden = rows[2*ar:2*ar+2]
            self.assertEqual(shown['messages'][1:], hidden['messages'][1:])
            a, b = [r['messages'][0]['content'].splitlines() for r in (shown, hidden)]
            self.assertEqual(a[:-1], b[:-1])
            self.assertEqual(len(a[-1].split(' | ')), 5)
            self.assertEqual(sum(x != y for x, y in zip(a[-1].split('|'), b[-1].split('|'))), 1)
            self.assertTrue(shown['answer'].startswith('0 '))
            self.assertEqual(hidden['answer'], ABSENT[ar])

    def test_single_visible_field_cannot_determine_presence(self):
        observed = set()
        for row in generate(self.foods, 5):
            lines = row['messages'][0]['content'].splitlines()[-2:]
            name = NAMES[row['nutrient']][1 if row['lang'] == 'en' else 2]
            count = sum((' | '+name+' ') in line for line in lines)
            observed.add((count, row['hidden']))
        self.assertEqual(observed, {(1, False), (1, True), (2, False), (0, True)})

    def test_reject_duplicate_food(self):
        with self.assertRaises(ValueError):
            list(make_pair(self.foods[0], self.foods[0], '1003', 0, 1, random.Random(1)))
