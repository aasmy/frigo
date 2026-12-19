from types import SimpleNamespace
import unittest

try:
    import torch
    from decoder import LanguageModel, Shape
    from incremental import Prefix, reply
    from posttrain import own_reply
except ImportError:
    torch = None


class Stub:
    def encode(self, text):
        return SimpleNamespace(ids=[9]*len(text))

    def decode(self, ids):
        return ','.join(map(str, ids))


@unittest.skipIf(torch is None, 'Requires training dependencies')
class IncrementalTests(unittest.TestCase):
    def setUp(self):
        torch.manual_seed(47)
        cfg = Shape(vocab=32, width=16, heads=4, layers=2, hidden=32, context=16)
        self.model = LanguageModel(cfg).eval()

    def test_prefill_and_every_position_match_full_logits(self):
        ids = [3, 12, 10, 1, 4, 23, 11, 8, 1, 3, 12, 10, 1, 4, 21, 19]
        with torch.inference_mode():
            for start in (1, 6, 16):
                state = Prefix(self.model)
                for end in range(start, len(ids)+1):
                    logits = state.advance(ids[:end] if end == start else ids[end-1:end])
                    full = self.model(torch.tensor([ids[:end]]), last=True)
                    torch.testing.assert_close(logits, full, rtol=1e-5, atol=1e-6)
                with self.assertRaises(ValueError):
                    state.advance([9])

    def test_no_state_shared_across_calls_or_overlong_prompts(self):
        for size in [2, 9, 2, 18]:
            messages = [dict(role='user', content='x'*size)]
            self.assertEqual(reply(self.model, Stub(), messages),
                             own_reply(self.model, Stub(), messages, device='cpu'))

    def test_rejects_empty_prefill_multi_token_append_and_training(self):
        state = Prefix(self.model)
        with self.assertRaises(ValueError):
            state.advance([])
        state.advance([3, 6])
        with self.assertRaises(ValueError):
            state.advance([4, 7])
        with self.assertRaises(ValueError):
            Prefix(self.model.train())
