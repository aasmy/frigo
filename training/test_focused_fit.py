from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

try:
    import torch
    from decoder import LanguageModel, Shape
    from focused_fit import Guard, checkpoint, restore, step, target_loss, trainable
    from posttrain import loss_on
except ImportError:
    torch = None


@unittest.skipIf(torch is None, 'Requires training dependencies')
class FocusedFitTests(unittest.TestCase):
    def setUp(self):
        torch.manual_seed(123)
        self.model = LanguageModel(Shape(vocab=32, width=16, heads=2, layers=3, hidden=32, context=16))
        self.params = trainable(self.model)
        self.opt = torch.optim.AdamW(self.params, lr=.001, foreach=False)
        self.batch = [([3, 7, 1, 4, 8, 1], [-100]*4+[8, 1]),
                      ([3, 7, 8, 1, 4, 9, 10, 1], [-100]*5+[9, 10, 1])]

    def test_sparse_projection_matches_dense_loss_and_gradients(self):
        a = target_loss(self.model, self.batch)
        b = loss_on(self.model, self.batch, 0, True, device='cpu')
        torch.testing.assert_close(a, b)
        left = torch.autograd.grad(a, self.params)
        right = torch.autograd.grad(b, self.params)
        for x, y in zip(left, right, strict=True):
            torch.testing.assert_close(x, y)

    def test_resume_restores_only_tail_and_optimizer(self):
        frozen = {k: v.detach().clone() for k, v in self.model.named_parameters() if not v.requires_grad}
        self.assertIn('tokens.weight', frozen)
        self.assertIn('layers.0.up.weight', frozen)
        with TemporaryDirectory() as folder:
            path = Path(folder)
            state = dict(signature='a', updates=1)
            _, count, _ = step(self.model, self.params, self.opt, [self.batch[:1], self.batch[1:]])
            self.assertEqual(count, 5)
            checkpoint(path, self.model, self.opt, state)
            step(self.model, self.params, self.opt, [self.batch])
            result = {k: v.clone() for k, v in self.model.state_dict().items()}
            with self.assertRaisesRegex(ValueError, 'Wrong'):
                restore(path, self.model, self.opt, 'b')
            self.assertEqual(restore(path, self.model, self.opt, 'a'), state)
            step(self.model, self.params, self.opt, [self.batch])
            for k, value in self.model.state_dict().items():
                self.assertTrue(torch.equal(value, result[k]))
                if k in frozen:
                    self.assertTrue(torch.equal(value, frozen[k]))

    def test_manual_stop_missing_sensor_and_high_temperature(self):
        with TemporaryDirectory() as folder, patch('focused_fit.check_power'):
            path = Path(folder)
            for temp in (None, float('nan'), 80):
                with patch('focused_fit.temperature', return_value=temp):
                    with self.assertRaises(InterruptedError):
                        Guard(path).wait()
            (path/'PAUSE').touch()
            with self.assertRaisesRegex(InterruptedError, 'Manual'):
                Guard(path).wait()
