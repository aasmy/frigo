from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock, patch

import torch

from decoder import LanguageModel, Shape
from experiment import read
from focused_fit import restore, trainable
from reply_fit import optimize, reviewed


class ReplyFitTests(unittest.TestCase):
    def test_reject_unpinned_review(self):
        with TemporaryDirectory() as d:
            folder = Path(d)
            report = folder/'review.json'
            report.write_text('{}')
            with self.assertRaisesRegex(ValueError, 'Different sentence'):
                reviewed(folder, report, 'unchanged')

    def test_resume_training_after_guard_interruption(self):
        model = LanguageModel(Shape(vocab=16, width=8, layers=3, heads=2, hidden=12))
        params = trainable(model)
        frozen = model.tokens.weight.detach().clone()
        optimizer = torch.optim.AdamW(params, lr=0.001)
        batch = [([2, 6, 7, 1], [-100, -100, 7, 1])]
        with TemporaryDirectory() as d:
            folder = Path(d)
            guard = Mock(heat=55)
            guard.wait.side_effect = [None, InterruptedError('power')]
            state = dict(signature='run', epoch=1, group=0, initial=None, selected=0,
                         updates=0, targets=0, epochs=[])
            optimize(model, params, optimizer, batch, batch, guard, folder, state)
            self.assertFalse((folder/'metrics.json').exists())
            recovered = restore(folder, model, optimizer, 'run')
            self.assertEqual(recovered['updates'], 0)
            with patch('reply_fit.validation', return_value=0.25):
                optimize(model, params, optimizer, batch, batch, Mock(heat=55), folder, recovered)
            result = read(folder/'metrics.json')
            self.assertTrue(result['finished'])
            self.assertEqual(result['fit']['selected'], 1)
            self.assertEqual(result['fit']['updates'], 2)
            torch.testing.assert_close(model.tokens.weight, frozen)
