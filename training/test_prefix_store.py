from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock

import torch

from decoder import LanguageModel, Shape
from focused_fit import Guard, target_loss, trainable
from frozen_layers import tail_loss
from prefix_store import create, Store


class StoreTests(unittest.TestCase):
    def setUp(self):
        torch.manual_seed(17)
        self.model = LanguageModel(Shape(vocab=32, width=16, heads=2, layers=4, hidden=32, context=16))
        self.params = trainable(self.model)
        self.rows = [([3, 8, 9, 4, 10, 1], [-100]*4+[10, 1]),
                     ([3, 8, 4, 11, 1], [-100]*3+[11, 1]),
                     ([3, 7, 2, 9, 4, 12, 13, 1], [-100]*5+[12, 13, 1])]
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = Path(tmp.name)/'cache'
        self.signature = create(self.path, self.model, self.rows, Mock())

    def open_store(self):
        return Store(self.path, self.signature, self.model, self.rows)

    def test_reorder_and_different_padding_after_tail_update(self):
        with torch.no_grad():
            self.params[0].add_(0.05)
        states = self.open_store()
        for order in ((2, 0), (1,), (1, 0, 2)):
            batch = [self.rows[i] for i in order]
            a = tail_loss(self.model, [states.get(i) for i in order], [y for _, y in batch])
            b = target_loss(self.model, batch)
            torch.testing.assert_close(a, b)
            for x, y in zip(torch.autograd.grad(a, self.params),
                            torch.autograd.grad(b, self.params), strict=True):
                torch.testing.assert_close(x, y)

    def test_copies_and_bounds(self):
        states = self.open_store()
        before = states.get(1)
        states.get(1).fill_(3.)
        self.assertTrue(torch.equal(before, states.get(1)))
        for index in (-1, len(self.rows)):
            with self.assertRaises(IndexError):
                states.get(index)

    def test_incompatible_inputs(self):
        with self.assertRaises(ValueError):
            Store(self.path, self.signature, self.model, self.rows[::-1])
        self.rows[0][1][-1] = 4
        with self.assertRaises(ValueError):
            self.open_store()
        self.rows[0][1][-1] = 1
        with torch.no_grad():
            self.model.pos.weight[0, 0].add_(1)
        with self.assertRaises(ValueError):
            self.open_store()

    def test_reject_changed_bytes_and_index(self):
        with (self.path/'states.f32').open('r+b') as stream:
            byte = stream.read(1)[0]
            stream.seek(0)
            stream.write(bytes([byte ^ 1]))
        with self.assertRaisesRegex(ValueError, 'cache'):
            self.open_store()
        with (self.path/'index.json').open('ab') as stream:
            stream.write(b' ')
        with self.assertRaisesRegex(ValueError, 'index'):
            self.open_store()

    def test_pause_cannot_publish_index_or_replace_existing_data(self):
        (self.path/'PAUSE').touch()
        out = self.path/'new'
        with self.assertRaises(InterruptedError):
            create(out, self.model, self.rows, Guard(self.path))
        self.assertFalse((out/'index.json').exists())
        with self.assertRaises(FileExistsError):
            create(self.path, self.model, self.rows, Mock())
        self.open_store()
