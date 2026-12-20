import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import Mock

import torch

from decoder import LanguageModel, Shape
from span_fit import SpanHead, assess, extract, gather, marginal, predict, stored_features


class SpanTests(unittest.TestCase):
    def setUp(self):
        self.row = dict(ids=[2, 5, 6, 7, 1], words=[('a', 1, 2, 1), ('b', 3, 3, 1)],
                        options=[(0, 0, 'a'), (0, 1, 'a b'), (1, 1, 'b')],
                        matches=[0], group='en-latest', record=1, side=0, answer='a')

    def test_equal_credit_for_any_matching_span_and_no_padding(self):
        scores = torch.tensor([[0., 0., 0., -torch.inf]], requires_grad=True)
        loss = marginal(scores, torch.tensor([[True, False, True, False]]))
        self.assertAlmostEqual(float(loss.detach()), float(torch.tensor(1.5).log()), places=6)
        loss.backward()
        self.assertLess(scores.grad[0, 0], 0)
        self.assertEqual(scores.grad[0, 0], scores.grad[0, 2])
        self.assertEqual(scores.grad[0, 3], 0)
        for mask in [[False]*4, [False]*3+[True]]:
            with self.assertRaises(ValueError):
                marginal(scores, torch.tensor([mask]))

    def test_model_context_and_control_use_the_same_offsets(self):
        base = LanguageModel(Shape(vocab=16, width=8, layers=1, heads=2, hidden=16)).eval()
        other = dict(self.row, ids=[2, 5, 6, 12, 1])
        first, second = extract(base, [self.row, other])
        torch.testing.assert_close(first[0, 0], base.tokens.weight[5:7].mean(0).half())
        torch.testing.assert_close(first[:, 0], second[:, 0])
        self.assertFalse(torch.equal(first[:, 1], second[:, 1]))

    def test_predictions_do_not_read_matching_spans_or_topic(self):
        other = dict(self.row, matches=[], topic='different', answer='missing')
        short = dict(other, words=[('a', 1, 1, 1)], options=[(0, 0, 'a')])
        vector = torch.randn(2, 2, 8)
        data = [self.row, other, short]
        features = [vector, vector, vector[:, :1]]
        inputs, _ = gather(data, features, [0, 1, 2], 1)
        head = SpanHead(size=8, width=8).eval()
        scores = head(*inputs)
        torch.testing.assert_close(scores[0], scores[1])
        self.assertTrue(torch.isneginf(scores[2, 1:]).all())
        a, b, c = predict(head, data, features, [0, 1, 2], 1)
        self.assertEqual(a, b)
        self.assertEqual(c, 'a')

    def test_pair_must_change_correctly(self):
        data = [self.row, dict(self.row, answer='b', side=1)]
        result = assess(data, [0, 1], ['a', 'a'], {'a'})
        self.assertEqual(result['all']['exact'], 1)
        self.assertEqual(result['all']['both'], 0)
        self.assertEqual(result['all']['identical'], 1)
        self.assertEqual(result['new']['rows'], 1)
        with self.assertRaises(ValueError):
            assess(data, [1, 0], ['b', 'a'], set())

    def test_resume_reuses_complete_shards_and_rejects_tampering(self):
        with TemporaryDirectory() as directory:
            folder = Path(directory)
            (folder/'settings.json').write_text('{}')
            rows = [self.row, self.row]
            guard = Mock()
            value = torch.randn(2, 2, 768).half()
            partial = Mock(side_effect=[[value], InterruptedError()])
            with self.assertRaises(InterruptedError):
                stored_features(folder, rows, partial, guard, chunk=1)
            resume = Mock(return_value=[value])
            restored = stored_features(folder, rows, resume, guard, chunk=1)
            resume.assert_called_once()
            for matrix in restored:
                torch.testing.assert_close(matrix, value)
            (folder/'words-0.json').write_text('{}')
            with self.assertRaises(ValueError):
                stored_features(folder, rows, resume, guard, chunk=1)
