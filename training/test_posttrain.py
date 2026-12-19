from types import SimpleNamespace
import unittest

try:
    import torch
    from tokenizers import Tokenizer
except ImportError:
    torch = None


class TinyVocabulary:
    def encode(self, text):
        if text == '<assistant>':
            return SimpleNamespace(ids=[4])
        return SimpleNamespace(ids=[ord(c)%20+5 for c in text])


@unittest.skipIf(torch is None, 'Requires training dependencies')
class InstructionTests(unittest.TestCase):
    def test_target_mask_and_role_tokens(self):
        from posttrain import encode_turn, own_prompt
        row = dict(messages=[dict(role='user', content='ab')], answer='xyz')
        x, y = encode_turn(TinyVocabulary(), row, True)
        self.assertEqual(x[:5], [3, 22, 23, 1, 4])
        self.assertEqual(y, [-100]*5+x[-4:])
        self.assertEqual(y[-1], 1)
        with self.assertRaises(ValueError):
            own_prompt(TinyVocabulary(), [dict(role='user', content='<assistant>')])

    def test_batched_loss_ignores_padding(self):
        from posttrain import batches, loss_on, supervised, encode_turn
        from decoder import Shape, LanguageModel
        model = LanguageModel(Shape(vocab=32, width=8, heads=2, layers=1, hidden=16, context=24))
        pairs = [encode_turn(TinyVocabulary(), dict(
            messages=[dict(role='user', content='x')], answer=text), True)
            for text in ('abc', 'defghi')]
        self.assertEqual(supervised(pairs), 11)
        self.assertEqual(len(list(batches(pairs, 12))), 2)
        self.assertEqual(len(list(batches(pairs, 24))), 1)
        loss = loss_on(model, pairs, 0, True, device='cpu')
        expected = sum(loss_on(model, [p], 0, True, device='cpu')*supervised([p])
                       for p in pairs)/11
        torch.testing.assert_close(loss, expected)
        loss.backward()
        self.assertTrue(torch.isfinite(model.tokens.weight.grad).all())

    def test_comparison_rejects_extra_numbers_and_wrong_choice(self):
        from posttrain import grade
        text = 'A (Beans) has 5 g per 100 g according to this survey.'
        r = dict(lang='en', topic='comparison', answer=text, quantity='5 g', choice='A')
        self.assertTrue(grade(r, text, True, 128)['comparison_fields'])
        for reply in (text+' 300', text.replace('5 g', '15 g'), text.replace('A ', 'B '),
                      text.replace('100 g', '100 ml'), text.replace('Beans', 'Rice')):
            self.assertFalse(grade(r, reply, True, 128)['comparison_fields'])
        self.assertFalse(grade(r, text, False, 128)['comparison_fields'])

    def test_blind_criteria_never_become_targets(self):
        from posttrain import encode_turn
        with self.assertRaises(ValueError):
            encode_turn(TinyVocabulary(), dict(messages=[], answer='', rubric='withheld'), True)
