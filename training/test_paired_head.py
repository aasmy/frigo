import unittest
from unittest.mock import Mock

import torch
from torch.nn import functional as F

from decoder import LanguageModel, Shape
from paired_head import Readout, assess, features, fit, objective, split


class ReadoutChecks(unittest.TestCase):
    def setUp(self):
        torch.manual_seed(47)
        self.model = LanguageModel(Shape(vocab=24, context=16, width=16, hidden=32,
                                         heads=2, layers=3)).eval().requires_grad_(False)
        self.projection = self.model.tokens.weight.detach()
        self.rows = [dict(record=k, group=g) for k in range(4) for g in ('a', 'b')]
        self.train, self.dev = split(self.rows, [3])
        self.x = torch.randn(8, 2, 16)
        self.y = torch.tensor([[6, 7]]*8)

    def test_initial_head_matches_decoder_with_mixed_padding(self):
        prompts = [[3, 10, 1, 4], [3, 11, 12, 1, 4, 8]]
        head = Readout(16)
        logits = head(features(self.model, prompts), self.projection)
        for i, prompt in enumerate(prompts):
            expected = self.model(torch.tensor([prompt]), last=True)
            torch.testing.assert_close(logits[i], expected[0, 0])

    def test_split_keeps_whole_kitchens(self):
        self.assertEqual(self.dev, [6, 7])
        self.assertEqual(self.train, list(range(6)))
        with self.assertRaises(ValueError):
            split(self.rows, [4])

    def test_unpaired_matches_ordinary_cross_entropy(self):
        scores = torch.randn(8, 2, 24)
        expected = F.cross_entropy(scores.reshape(-1, 24), self.y.flatten())
        torch.testing.assert_close(objective(scores, self.y, 0), expected)

    def test_different_development_labels_cannot_change_weights(self):
        def trial(labels):
            return fit(self.projection, self.x, labels, self.rows, self.train, self.dev,
                       1., Mock(), 31, 2)
        head, history = trial(self.y)
        changed = self.y.clone()
        changed[self.dev] = 10+changed[self.dev]
        other, _ = trial(changed)
        self.assertEqual(history[-1]['all']['pairs'], 2)
        for a, b in zip(head.parameters(), other.parameters(), strict=True):
            torch.testing.assert_close(a, b, rtol=0, atol=0)
        self.assertIsNone(self.projection.grad)

    def test_full_vocabulary_and_two_choice_success_are_separate(self):
        class Fixed:
            def __call__(self, x, projection):
                result = torch.zeros(len(x), 2, 24)
                result[:, 0, 6] = result[:, 1, 7] = 1
                result[:, :, 10] = 2
                return result
        stats = assess(Fixed(), self.projection, self.x, self.y, self.rows, self.dev)['all']
        self.assertEqual((stats['both'], stats['paired']), (0, 2))
