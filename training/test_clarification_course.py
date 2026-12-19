from collections import Counter
import unittest

from answer_course import grounded
from boundaries import normalize
from clarification_course import revise


class ClarificationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.original = grounded()['train']
        cls.rows = revise(cls.original)

    def test_updates_only_repeated_answer_text(self):
        changes = Counter()
        for a, b in zip(self.original, self.rows, strict=True):
            self.assertEqual(dict(a, answer=b['answer']), b)
            if a != b:
                changes[a['topic']] += 1
        self.assertEqual(changes, {'card_outside': 288, 'card_missing': 288})
        freq = Counter((r['lang'], normalize(r['answer'])) for r in self.rows)
        self.assertLessEqual(max(freq.values()), 18)

    def test_known_serving_sizes_are_used(self):
        hits = 0
        for row in self.rows:
            question = row['messages'][-1]['content']
            for phrase, expected in [('half the batch', 'halve'), ('لنص الكمية', 'ع تنين'),
                                     ('whole thing including', 'whole dish'),
                                     ('بكل الصحن مع الإضافة', 'للصحن كله')]:
                if phrase in question:
                    hits += 1
                    self.assertIn(expected, row['answer'])
        self.assertEqual(hits, 32)

    def test_unknown_or_missing_pattern_rejected(self):
        row = next(r for r in self.original if r['topic'] == 'card_missing')
        with self.assertRaisesRegex(ValueError, 'Unknown'):
            revise([dict(row, ref=0)])
        with self.assertRaisesRegex(ValueError, 'Incomplete'):
            revise([row])
