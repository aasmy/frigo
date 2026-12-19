import unittest

try:
    import torch
    import numpy as np
except ImportError:
    torch = None


@unittest.skipIf(torch is None, 'Requires local training dependencies')
class PretrainingTests(unittest.TestCase):
    def test_stream_resume_and_single_pass(self):
        from pretrain import Stream
        values = np.arange(37)
        original = Stream(values, 47, columns=6)
        restarted = Stream(values, 47, columns=6)
        self.assertEqual(sorted(original.get(i)[0] for i in range(6)), list(range(0, 36, 6)))
        for i in range(11, 22):
            np.testing.assert_array_equal(original.get(i), restarted.get(i))
            self.assertEqual(len(original.get(i)), 7)

    def test_no_future_leakage(self):
        from decoder import Shape, LanguageModel
        small = Shape(vocab=128, width=32, heads=4, layers=2, hidden=48, context=10)
        model = LanguageModel(small).eval()
        tokens = torch.tensor([[1, 2, 3, 4], [1, 2, 3, 9]])
        with torch.no_grad():
            logits = model(tokens)
            torch.testing.assert_close(logits[0, :-1], logits[1, :-1])
            self.assertFalse(torch.allclose(logits[0, -1], logits[1, -1]))
            torch.testing.assert_close(logits[:, -1:], model(tokens, last=True))

    def test_thermal_pacing(self):
        from pretrain import cooling_delay
        self.assertGreater(cooling_delay(0.1, 83), cooling_delay(0.1, 80))
        self.assertGreater(cooling_delay(0.1, None), 0.1)
        self.assertLess(cooling_delay(0.1, 70), 0.1)
        self.assertEqual(cooling_delay(0.1, 78), 0.1)
        self.assertGreaterEqual(cooling_delay(0, 60), 0)

    def test_schedule_warms_up_and_decays(self):
        from pretrain import PEAK_LR, schedule
        self.assertLess(schedule(0), schedule(.03))
        self.assertAlmostEqual(schedule(.03), PEAK_LR)
        self.assertLess(schedule(.8), schedule(.5))
        self.assertAlmostEqual(schedule(1), PEAK_LR / 10)
