import unittest
from collections import Counter
from itertools import combinations

from answer_fields import fold, numbers
from market_course import generate, phrases, vocabulary


class MarketTests(unittest.TestCase):
    def test_names_and_phrases_partitioned_together(self):
        for a, b in combinations(vocabulary().values(), 2):
            for i in (0, 1):
                self.assertFalse({fold(p[i]) for p in a} & {fold(p[i]) for p in b})
        for group in phrases().values():
            for i in (0, 1):
                self.assertEqual(len({fold(p[i]) for p in group}), 12)

    def test_one_changed_turn_per_contrast(self):
        bank, names = phrases(), vocabulary()
        for split in names:
            rows = list(generate(split, names[split], bank, 12))
            self.assertEqual(len(rows), 144)
            self.assertEqual(sum(r['missing'] for r in rows), 18)
            for a, b in zip(rows[::2], rows[1::2], strict=True):
                left, right = a['messages'], b['messages']
                self.assertEqual([i for i, (x, y) in enumerate(zip(left, right, strict=True))
                                  if x != y], [len(left)-3])
                self.assertNotEqual(fold(a['answer']), fold(b['answer']))
                if a['missing'] or b['missing']:
                    self.assertEqual(numbers(left[-3]['content']), numbers(right[-3]['content']))

    def test_repeatable_with_mixed_digit_forms_and_openings(self):
        bank = phrases()
        names = vocabulary()['train']
        rows = list(generate('train', names, bank, 60))
        self.assertEqual(rows, list(generate('train', names, bank, 60)))
        formats = Counter((len(r['messages']), r['answer'].isascii()) for r in rows
                          if r['lang'] == 'ar' and r['topic'] == 'weight' and not r['missing'])
        self.assertEqual(set(formats), {(n, flag) for n in (4, 6) for flag in (True, False)})
