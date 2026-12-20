import unittest

from span_review import score


class SpanReviewTests(unittest.TestCase):
    def setUp(self):
        self.rows = [dict(topic='weight', side=i, answer=a) for i, a in enumerate(('125', 'unknown'))]
        self.data = [dict(group='en-weight', record=4, options=[(0, 0, '125'), (1, 1, 'unknown')]),
                     dict(group='en-weight', record=4, options=[(0, 0, '340'), (1, 1, 'Unknown')])]

    def test_compare_literal_and_normalized_answers_only_from_prompt(self):
        stats = score(self.rows, self.data, ['125', 'Unknown'], {'125'})
        self.assertEqual(stats['all']['literal'], 1)
        self.assertEqual(stats['all']['reachable'], 2)
        self.assertEqual(stats['all']['both'], 1)
        self.assertEqual(stats['new']['missing_correct'], 1)
        self.assertEqual(stats['seen']['rows'], 1)
        with self.assertRaises(ValueError):
            score(self.rows, self.data, ['125', '999'], set())

    def test_missing_answer_and_unreachable_target_remain_in_denominator(self):
        self.data[1]['options'].pop()
        stats = score(self.rows, self.data, ['125', '340'], set())['all']
        self.assertEqual(stats['reachable'], 1)
        self.assertEqual(stats['rows'], 2)
        self.assertEqual(stats['digits_when_missing'], 1)
        self.assertEqual(stats['both'], 0)

    def test_weight_does_not_always_appear_first(self):
        for i, r in enumerate(self.rows):
            r.update(side=1-i, missing=i == 1)
        stats = score(self.rows, self.data, ['125', 'Unknown'], set())['all']
        self.assertEqual(stats['missing_correct'], 1)
        self.assertEqual(stats['digits_when_missing'], 0)
        with self.assertRaises(ValueError):
            score(self.rows[:1], self.data[:1], ['125'], set())
