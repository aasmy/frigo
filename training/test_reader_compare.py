import unittest

from reader_compare import inspect, overlap


class PanelComparisonTests(unittest.TestCase):
    def test_absence_is_separate_from_a_wrong_choice_or_a_missed_value(self):
        slots = [('A', 'protein', '1 g FDC 111111'), ('B', 'fat', '1 g FDC 222222')]
        source = [('query', 1, slots)]
        examples = [dict(group='brief', target=k, index=0, answer='1 g FDC 111111')
                    for k in [0, 0, 0, 4, 4]]
        counts = inspect(examples, source, [0, 4, 1, 1, 4])
        self.assertEqual(counts['all'], counts['ar-brief'])
        self.assertEqual(counts['all'], dict(rows=5, available=3, right=2, shown=3, right_value=1,
                                           wrong_when_missing=1, wrong_slot=1, missed=1))

    def test_refuse_incomplete_or_out_of_bounds_decisions(self):
        questions = [dict(index=0, group='short', target=4, answer='unknown')]
        for decisions in ([], [-1], [5]):
            with self.assertRaises(ValueError):
                inspect(questions, [('query', 0, [])], decisions)

    def test_wording_check_ignores_case_and_punctuation(self):
        with self.assertRaisesRegex(ValueError, 'Training question'):
            overlap(['A, how much protein?'], [dict(question='a how much protein!')])
