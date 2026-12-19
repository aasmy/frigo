import unittest

try:
    import torch
    import tokenizers
    import safetensors
except ImportError:
    torch = None

from dialogues import datasets


@unittest.skipIf(torch is None, 'Use the local training environment for the decoder tests')
class DecoderTests(unittest.TestCase):
    def test_byte_vocabulary_round_trip_and_label_mask(self):
        from own import tokenizer_for, encode_prompt, samples, END
        rows = datasets(True)['train']
        tok = tokenizer_for(rows)
        # These words were never in the vocabulary training fixtures.
        text = 'quince, ñandú, مشمش 🥝'
        self.assertEqual(tok.decode(tok.encode(text).ids), text)
        prompt = encode_prompt(tok, rows[0]['messages'])
        x, y = samples(tok, rows[:1])[0]
        self.assertEqual(x[:len(prompt)].tolist(), prompt)
        self.assertTrue((y[:len(prompt)-1] == -100).all())
        self.assertEqual(y[-1].item(), END)
        self.assertEqual(tok.decode(y[len(prompt)-1:-1].tolist()), rows[0]['answer'])

    def test_no_future_token_leakage(self):
        from own import Decoder
        model = Decoder(64).eval()
        with torch.no_grad():
            y = model(torch.tensor([[5, 6, 7, 8], [5, 6, 7, 9]]))
        torch.testing.assert_close(y[0, :3], y[1, :3])
        self.assertFalse(torch.allclose(y[0, 3], y[1, 3]))
