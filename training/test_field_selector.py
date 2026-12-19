import random
import unittest

import torch

from field_selector import Selector, copy_answer, encode, label, metrics, parse, vocabulary
from measurement_cards import make_pair


class FieldSelectorTests(unittest.TestCase):
    def setUp(self):
        values = {'1003': '0', '1004': '2.1', '1005': '8', '1079': '1.2'}
        first = dict(id=123456, title='Alpha', values=values)
        second = dict(id=123457, title='Beta', values=dict(values, **{'1003': '1'}))
        self.rows = list(make_pair(first, second, '1003', 0, 0, random.Random(2)))
        self.data = [parse(row['messages']) for row in self.rows]
        self.vocab = vocabulary(self.data)

    def test_no_value_or_source_shortcut(self):
        context, request = self.rows[0]['messages']
        changed = dict(context, content=context['content'].replace('0 g |', '4 g |')
                       .replace('protein 0 g', 'protein 4 g').replace('123456', '654321'))
        other = parse([changed, request])
        for a, b in zip(encode([other], self.vocab), encode(self.data[:1], self.vocab)):
            self.assertTrue(torch.equal(a, b))
        target = label(self.rows[0], *self.data[0][1:])
        self.assertEqual(copy_answer(other, target), '4 g FDC 654321')
        self.assertEqual(copy_answer(self.data[0], target), '0 g FDC 123456')

    def test_permutations_reorder_only_slot_scores(self):
        x, keys = encode(self.data, self.vocab)
        model = Selector(len(self.vocab)+2)
        scores = model(x, keys)
        order = [2, 3, 1, 0]
        torch.testing.assert_close(model(x, keys[:, order]), scores[:, order+[4]])

    def test_unsafe_and_missing_outputs_are_distinct(self):
        targets = [label(r, ar, slots) for r, (_, ar, slots) in zip(self.rows, self.data)]
        expected = [r['answer'] for r in self.rows]
        result = metrics(self.data, expected, targets, [4, 1, targets[2], 4])
        self.assertEqual(result['en']['false_value'], 1)
        self.assertEqual(result['en']['false_abstention'], 1)
        self.assertEqual(result['ar']['right_slot'], 2)
        self.assertEqual(result['all']['right_text'], 2)

    def test_malformed_cards_rejected(self):
        context, request = self.rows[0]['messages']
        for before, after in [('FDC 123456', 'FDC 123457'), ('protein 0 g', 'protein 1 kg'),
                              ('protein 0 g', 'protein 101 g'), ('A |', 'B |')]:
            altered = dict(context, content=context['content'].replace(before, after))
            with self.assertRaises(ValueError):
                parse([altered, request])
