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

    def test_warm_start_depends_on_frozen_inputs(self):
        from dataclasses import asdict
        from pathlib import Path
        from tempfile import TemporaryDirectory
        from decoder import Shape
        from experiment import digest, write
        from pretrain import verified_parent
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root/'best.safetensors').write_bytes(b'fixture')
            hashes = {f'{split}-{lang}-{kind}.bin': 'old'
                      for split in ('dev', 'train') for lang in ('ar', 'en')
                      for kind in ('general', 'chat', 'food')}
            hashes['tokenizer.json'] = 'frozen'
            cfg = Shape()
            write(root/'config.json', dict(shape=asdict(cfg), hashes=hashes))
            result = dict(status='finished', best_step=99, best_sha256=digest(root/'best.safetensors'))
            write(root/'result.json', result)
            updated = {k: 'new' if k.startswith('train-') else v for k, v in hashes.items()}
            self.assertEqual(verified_parent(root, cfg, updated)['step'], 99)
            for field in ('dev-ar-chat.bin', 'dev-en-food.bin', 'tokenizer.json'):
                with self.assertRaises(ValueError):
                    verified_parent(root, cfg, {**updated, field: 'changed'})
            with self.assertRaises(ValueError):
                verified_parent(root, cfg, hashes)
            write(root/'result.json', dict(result, status='paused'))
            with self.assertRaises(ValueError):
                verified_parent(root, cfg, updated)
            write(root/'result.json', result)
            (root/'best.safetensors').write_bytes(b'changed')
            with self.assertRaises(ValueError):
                verified_parent(root, cfg, updated)

    def test_saved_state_replays_the_next_optimizer_step(self):
        from pathlib import Path
        from tempfile import TemporaryDirectory
        from pretrain import save_state

        def step(model, optimizer):
            optimizer.zero_grad(set_to_none=True)
            loss = model(torch.tensor([[1.0, 2.0]])).square().sum()
            loss.backward()
            optimizer.step()

        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            model = torch.nn.Linear(2, 1)
            opt = torch.optim.AdamW(model.parameters(), lr=0.001)
            step(model, opt)
            state = {'step': 1, 'blocks': {'train-ar-general': 3}}
            save_state(root, state, model, opt)
            step(model, opt)
            restored = torch.load(root/'resume.pt', weights_only=True)
            self.assertEqual(restored['state'], state)
            self.assertFalse((root/'resume.pending').exists())
            replica = torch.nn.Linear(2, 1)
            replica.load_state_dict(restored['weights'])
            other = torch.optim.AdamW(replica.parameters())
            other.load_state_dict(restored['optimizer'])
            step(replica, other)
            for expected, actual in zip(model.parameters(), replica.parameters(), strict=True):
                torch.testing.assert_close(actual, expected, atol=0, rtol=0)

    def test_thermal_pause_and_continuation_schedule(self):
        from pretrain import thermal_pause, schedule, CONTINUE_LR
        for t in (None, float('nan'), float('inf'), 84, 90):
            self.assertTrue(thermal_pause(t))
        self.assertFalse(thermal_pause(65))
        self.assertAlmostEqual(schedule(.03, CONTINUE_LR), CONTINUE_LR)
        self.assertAlmostEqual(schedule(1, CONTINUE_LR), CONTINUE_LR/10)

    def test_rehearsal_distribution_and_ancestry(self):
        from collections import Counter
        from pretrain import replay_topic, restore_moments
        for lang, chat in [('en', 18), ('ar', 6)]:
            mix = Counter(replay_topic(i/1000, lang) for i in range(1000))
            self.assertEqual(mix, {'prior-chat': chat, 'prior-food': 60-chat,
                                   'prior-general': 200, 'food': 70, 'general': 670})
        model = torch.nn.Linear(2, 1)
        optimizer = torch.optim.AdamW(model.parameters(), lr=.01)
        record = dict(state=dict(step=9, best_step=9), weights=model.state_dict(),
                      optimizer=optimizer.state_dict())
        other = torch.optim.AdamW(model.parameters(), lr=.03)
        restore_moments(model, other, record, dict(step=9))
        self.assertEqual(other.param_groups[0]['lr'], .01)
        with self.assertRaises(ValueError):
            restore_moments(model, other, record, dict(step=8))
        changed = {name: value.clone()+1 for name, value in model.state_dict().items()}
        with self.assertRaises(ValueError):
            restore_moments(model, other, dict(record, weights=changed), dict(step=9))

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
