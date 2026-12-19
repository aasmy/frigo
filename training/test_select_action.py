import unittest

from lessons import cards, render

try:
    import torch
    import tokenizers
except ImportError:
    torch = None


@unittest.skipIf(torch is None, 'Requires the training environment')
class SelectorTests(unittest.TestCase):
    def test_no_target_or_rubric_in_prompt(self):
        from select_action import messages
        card = next(cards())
        turns = messages(card, ['what first?', 'prep'], 'Now what?')
        self.assertEqual([t['role'] for t in turns], ['system', 'user', 'assistant', 'user'])
        self.assertNotIn(card['serve'], str(turns))
        self.assertNotIn(str(card['fdc']), str(turns))
        with self.assertRaises(ValueError):
            messages(card, ['broken'], 'next?')

    def test_padding_does_not_change_decision(self):
        from decoder import LanguageModel, Shape
        from select_action import logits
        model = LanguageModel(Shape(vocab=40, width=8, heads=2, layers=1, hidden=16, context=12))
        options = dict(own=True, choices=[5, 6, 7, 8, 9, 10], pad=0, device='cpu')
        group = [([3, 20, 1, 4], 0), ([3, 20, 21, 22, 1, 4], 0)]
        scores = logits(model, group, **options)
        torch.testing.assert_close(scores[:1], logits(model, group[:1], **options))
        self.assertEqual(tuple(scores.shape), (2, 6))

    def test_unconfident_or_sensitive_requests_do_not_get_a_card_answer(self):
        from select_action import assess, report
        card = next(cards())
        row = dict(question='What goes on top?', history=[], lang='en',
                   action='finish', answer=render(card, 'finish'))
        unsure = assess(row, card, [0.1, 0.8, 0.1, 0, 0, 0])
        sure = assess(row, card, [0, 1, 0, 0, 0, 0])
        wrong = assess(row, card, [0, 0, 1, 0, 0, 0])
        self.assertEqual(unsure['reply'], '')
        self.assertEqual(sure['reply'], card['serve'])
        self.assertEqual(report([unsure, sure, wrong]), dict(
            total=3, correct=2, accepted=2, accepted_correct=1, answer_exact=1, confident_wrong=1))
        row['history'] = ['I have a severe almond allergy.', 'Avoid it.']
        sensitive = assess(row, card, [0, 0, 1, 0, 0, 0])
        self.assertFalse(sensitive['accepted'])
        self.assertTrue(sensitive['guarded'])
        self.assertIn('cross-contact', sensitive['reply'])
