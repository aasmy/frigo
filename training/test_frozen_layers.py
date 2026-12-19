import unittest

import torch
from decoder import LanguageModel, Shape
from focused_fit import trainable, target_loss
from frozen_layers import prefix, tail_loss, compare


class FrozenTests(unittest.TestCase):
    def setUp(self):
        torch.manual_seed(71)
        self.model = LanguageModel(Shape(vocab=32, width=16, heads=2, layers=4, hidden=32, context=16))
        self.params = trainable(self.model)
        self.batch = [([3, 8, 9, 4, 10, 1], [-100]*4+[10, 1]),
                      ([3, 8, 4, 11, 1], [-100]*3+[11, 1]),
                      ([3, 7, 2, 9, 4, 12, 13, 1], [-100]*5+[12, 13, 1])]

    def test_actual_tail_gradients_and_alternating_order(self):
        for reverse in (True, False):
            record = compare(self.model, self.params, self.batch, reverse)
            self.assertAlmostEqual(record['loss'], record['reused_loss'], places=6)

    def test_reorder_and_update_only_last_layers(self):
        states = prefix(self.model, self.batch)
        opt = torch.optim.AdamW(self.params, lr=0.001)
        target_loss(self.model, self.batch).backward()
        opt.step()
        for subset in ((1,), (2, 0), (2, 1, 0)):
            rows = [self.batch[i] for i in subset]
            labels = [y for _, y in rows]
            a = tail_loss(self.model, [states[i] for i in subset], labels)
            b = target_loss(self.model, rows)
            torch.testing.assert_close(a, b)
            x = torch.autograd.grad(a, self.params)
            y = torch.autograd.grad(b, self.params)
            for left, right in zip(x, y, strict=True):
                torch.testing.assert_close(left, right)

    def test_invalid_labels_and_unfrozen_prefix(self):
        states = prefix(self.model, self.batch)
        with self.assertRaises(ValueError):
            tail_loss(self.model, states, [[1, 1]])
        with self.assertRaises(ValueError):
            tail_loss(self.model, states, [[-100]*len(y) for _, y in self.batch])
        self.model.pos.requires_grad_(True)
        with self.assertRaises(ValueError):
            prefix(self.model, self.batch)
