import math
import unittest

import torch
from torch.nn import functional as F

from paired_loss import branch, contrast


class PairedLoss(unittest.TestCase):
    def test_divergence_can_be_after_shared_words_or_at_stop(self):
        self.assertEqual(branch([7, 8, 9, 1], [7, 8, 5, 1]), (2, 9, 5))
        self.assertEqual(branch([7, 1], [7, 8, 1]), (1, 1, 8))
        for invalid in ([7], [7, 1], [3, 1], [1]):
            with self.assertRaises(ValueError):
                branch([7, 1], invalid)

    def test_ties_and_gradient_only_on_the_changed_tokens(self):
        logits = torch.zeros(1, 2, 9, requires_grad=True)
        tokens = torch.tensor([[5, 6]])
        loss = contrast(logits, tokens)
        self.assertAlmostEqual(loss.item(), math.log(2))
        loss.backward()
        expected = torch.zeros_like(logits)
        expected[0, 0, 5:7] = torch.tensor([-.25, .25])
        expected[0, 1, 5:7] = torch.tensor([.25, -.25])
        torch.testing.assert_close(logits.grad, expected)

    def test_order_and_explicit_two_class_loss(self):
        scores = torch.randn(2, 2, 10)
        labels = torch.tensor([[5, 6], [1, 7]])
        expected = torch.stack([F.cross_entropy(s[:, t], torch.arange(2))
                                for s, t in zip(scores, labels)]).mean()
        torch.testing.assert_close(contrast(scores, labels), expected)
        torch.testing.assert_close(contrast(scores.flip(1), labels.flip(1)), expected)
        self.assertTrue(torch.isfinite(contrast(scores*1e5, labels)))

    def test_reject_invalid_pairs(self):
        for labels in ([[5, 5]], [[-1, 6]], [[6, 9]], [[1]], [[5., 6.]]):
            with self.assertRaises(ValueError):
                contrast(torch.zeros(1, 2, 8), torch.tensor(labels))
        with self.assertRaises(ValueError):
            contrast(torch.full((1, 2, 8), float('inf')), torch.tensor([[6, 7]]))
