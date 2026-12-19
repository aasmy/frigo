import unittest

from field_probe import compare


class FieldPreferences(unittest.TestCase):
    def setUp(self):
        self.rows = [dict(lang='ar', ref=1, hidden=hidden, answer=answer,
                          messages=[str(hidden), 'same question'])
                     for hidden, answer in [(False, '5 g'), (True, 'absent')]]

    def test_prefers_the_correct_answer_in_both_contexts(self):
        def score(row):
            return 1 if row['hidden'] == (row['answer'] == 'absent') else 3
        totals = compare(self.rows[::-1], score)['summary']['ar']
        self.assertEqual(totals['both'], 1)
        self.assertEqual(totals['both_improved'], 1)
        self.assertEqual(totals['always_quantity'], 0)

    def test_bias_is_separate_from_sensitivity(self):
        for losses, field in [([1, 4, 2, 3], 'always_quantity'), ([3, 2, 4, 1], 'always_absent')]:
            scores = iter(losses)
            totals = compare(self.rows, lambda _: next(scores))['summary']['ar']
            self.assertEqual(totals['both'], 0)
            self.assertEqual(totals['both_improved'], 1)
            self.assertEqual(totals[field], 1)

    def test_ties_and_invalid_loss(self):
        totals = compare(self.rows, lambda _: 1)['summary']['ar']
        self.assertEqual(totals['tied'], 1)
        self.assertEqual(totals['supplied']+totals['absent'], 0)
        with self.assertRaises(ValueError):
            compare(self.rows, lambda _: float('nan'))

    def test_reject_unmatched_or_repeated_evidence(self):
        for rows in (self.rows[:1], self.rows*2,
                     [self.rows[0], dict(self.rows[1], messages=['card', 'edited'])]):
            with self.assertRaises(ValueError):
                compare(rows, lambda _: 1)
