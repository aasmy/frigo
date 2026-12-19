from collections import Counter
import unittest

from notebook_course import UNKNOWN, check, expected, generate
from pantry_course import cards


class NotebookTests(unittest.TestCase):
    def setUp(self):
        pair = cards(['Small salad|سلطة صغيرة|herbs;lemon;cabbage;radish|أعشاب;ليمون;ملفوف;فجل'])
        self.rows = list(generate(pair))

    def test_all_contrasts_and_equal_missing_rates(self):
        self.assertEqual(check(self.rows), 12)
        self.assertEqual(len(self.rows), 48)
        self.assertEqual(Counter(r['answer'] for r in self.rows if r['answer'] in UNKNOWN),
                         {x: 4 for x in UNKNOWN})
        for row in self.rows:
            self.assertEqual(row['answer'], expected(row))

    def test_check_reads_actual_ledger(self):
        row = next(r for r in self.rows if r['topic'] == 'recorded' and r['side'] == 0)
        note = row['messages'][-3]
        note['content'] = note['content'].replace(' = '+row['answer']+' g', ' = 456 g')
        self.assertEqual(expected(row), '456')
        with self.assertRaisesRegex(ValueError, 'Target differs'):
            check(self.rows)

    def test_changed_answer_or_missing_language_fails(self):
        with self.assertRaisesRegex(ValueError, 'Incomplete'):
            check(self.rows[:-1])
        self.rows[0]['answer'] = 'something else'
        with self.assertRaisesRegex(ValueError, 'Target differs'):
            check(self.rows)

    def test_identical_histories_fail(self):
        left, right = self.rows[:2]
        right['messages'] = left['messages']
        right['answer'] = left['answer']
        with self.assertRaises(ValueError):
            check(self.rows)

    def test_no_double_use_or_ambiguous_numbers(self):
        row = next(r for r in self.rows if r['topic'] == 'recorded')
        note = row['messages'][-3]
        header, a, b = note['content'].splitlines()
        note['content'] = '\n'.join([header, a, a])
        with self.assertRaisesRegex(ValueError, 'ledger'):
            expected(row)
        note['content'] = '\n'.join([header, a, b.replace(' g', ' kg')])
        with self.assertRaisesRegex(ValueError, 'ledger'):
            expected(row)
