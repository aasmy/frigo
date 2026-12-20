import unittest

from reader_fit import expand


class WordingExpansion(unittest.TestCase):
    def setUp(self):
        self.slots = [('A', 'protein', '25 g FDC 111111'), ('A', 'fat', '0 g FDC 111111'),
                      ('B', 'protein', '26 g FDC 222222'), ('B', 'fat', '0 g FDC 222222')]
        self.data = [('How much protein is listed for A?', 0, self.slots),
                     ('How much dietary fiber is listed for B?', 0, self.slots),
                     ('قديش في دهون بالخيار ب؟', 1, [('ب', 'دهون', '7 غ FDC 222222')])]

    def test_examples_and_targets_stay_aligned(self):
        for seed in range(20):
            result = list(expand(self.data, [0, 4, 0], seed))
            self.assertEqual(len(result), 12)
            for i, expected in enumerate([0, 4, 0]):
                group = result[i*4:i*4+4]
                self.assertEqual([label for item, label in group], [expected]*3+[4])
                self.assertEqual(group[0][0], self.data[i])
                for item, _ in group:
                    self.assertEqual(item[1:], self.data[i][1:])

    def test_repetition_is_deterministic_and_never_adds_source_numbers(self):
        first = list(expand(self.data, [0, 4, 0], 47))
        self.assertEqual(first, list(expand(self.data, [0, 4, 0], 47)))
        for (question, _, _), _ in first:
            self.assertNotIn('111111', question)
            self.assertNotIn('222222', question)

    def test_missing_or_conflicting_tags_fail(self):
        for query in ('protein please', 'A and B fat', 'B fat and protein'):
            with self.assertRaises(ValueError):
                list(expand([(query, 0, self.slots)], [4], 42))
