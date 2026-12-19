import unittest

from history_course import scenarios, TEXT
from preference_probe import measures, probe


class PreferenceTests(unittest.TestCase):
    def test_preference_can_improve_without_changing_the_winner(self):
        result = measures([1, 4], [2, 3])
        self.assertEqual(result['correct'], 1)
        self.assertTrue(result['both_improved'])
        self.assertFalse(result['both'])
        self.assertEqual(result['mean_gain'], 1)

    def test_ties_have_no_credit_and_nonfinite_losses_fail(self):
        self.assertEqual(measures([1, 1], [1, 1])['correct'], 0)
        for loss in (-1, float('nan'), float('inf')):
            with self.assertRaises(ValueError):
                measures([1, loss], [0, 1])

    def test_compares_each_answer_with_both_histories(self):
        rows = [r for s, r in scenarios(TEXT.read_text('utf-8-sig').splitlines())
                if s == 'test' and r['topic'] == 'recall']
        def measure(row):
            return 1 if row['selected'] in row['answer'] else 3
        result = probe(rows, measure)
        self.assertEqual(len(result['details']), 10)
        for lang in ('en', 'ar'):
            self.assertEqual(result['summary'][lang], dict(
                pairs=5, correct=10, both=5, both_improved=5, mean_gain=2))
        with self.assertRaisesRegex(ValueError, 'Incomplete'):
            probe(rows[1:], measure)
