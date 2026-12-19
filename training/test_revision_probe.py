import unittest

from revision_check import cases, result
from revision_probe import compare
from posttrain import grade


class ProbeChecks(unittest.TestCase):
    def setUp(self):
        self.rows = list(cases())
        self.wrong = result(self.rows, [grade(r, '...', True, 128) for r in self.rows])
        self.targets = {(r['kitchen'], r['lang'], r['topic'], r['side']): r['answer']
                        for r in self.rows}

    def test_perfect_preference_is_separate_from_generation(self):
        def oracle(row):
            k = row['kitchen'], row['lang'], row['topic'], row['side']
            return 0.25 if self.targets[k] == row['answer'] else 1.25
        scores = compare(self.rows, self.wrong, oracle)
        for group in scores['totals'].values():
            self.assertEqual(group['generated'], 0)
            self.assertEqual(group['both_preferred'], 6)
            self.assertEqual(group['both_improved'], 6)
            self.assertEqual(group['mean_gain'], 1)

    def test_equal_losses_are_not_positive_evidence(self):
        values = compare(self.rows, self.wrong, lambda _: 1)
        for group in values['totals'].values():
            self.assertEqual(group['preferred'], 0)
            self.assertEqual(group['both_improved'], 0)
            self.assertEqual(group['mean_gain'], 0)

    def test_missing_and_reordered_pairs_fail(self):
        with self.assertRaises(ValueError):
            compare(self.rows[1:], self.wrong, lambda _: 1)
        with self.assertRaises(ValueError):
            compare(self.rows[::-1], self.wrong, lambda _: 1)
        with self.assertRaises(ValueError):
            compare(self.rows, {}, lambda _: 1)
