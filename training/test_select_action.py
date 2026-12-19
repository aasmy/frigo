import unittest

from lessons import cards, render

try:
    import torch
    import tokenizers
except ImportError:
    torch = None


@unittest.skipIf(torch is None, 'Requires the training environment')
class SelectorTests(unittest.TestCase):
    def test_energy_requires_an_explicit_matching_basis(self):
        from select_action import assess
        for card in cards():
            name = card['main']
            arabic = card['lang'] == 'ar'
            row = dict(question=(f'كم سعرة في ١٠٠ غ من {name} ني؟' if arabic
                                 else f'How many calories in 100g of raw {name}?'),
                       history=[], lang=card['lang'], action='raw', answer=render(card, 'raw'))
            sure = [0, 0, 0, 1, 0, 0]
            self.assertTrue(assess(row, card, sure)['accepted'], row)
            questions = ([
                f'كم بروتين في ١٠٠ غ من {name} ني؟', f'كم سعرة في ١٨٠ غ من {name} ني؟',
                f'كم سعرة في ١٠٠ غ من {name} مطبوخ؟', f'كم سعرة في ١٠٠ غ من {name} ني مع زيت؟',
                f'كم سعرة في ١٠٠ غ من عصير {name} ني؟',
            ] if arabic else [
                f'Protein in 100 g raw {name}?', f'Calories in 250g of raw {name}?',
                f'Energy in 100g cooked {name}?', f'Calories in 100g of raw {name} and oil?',
                f'Energy in 100g of raw {name} juice?', f'Calories in -100g raw {name}?',
                f'Energy in 1.100g raw {name}?', f'Calories in 100g of raw {name} twice?',
            ])
            for question in questions:
                result = assess(dict(row, question=question), card, sure)
                self.assertTrue(result['eligible'])
                self.assertFalse(result['accepted'], question)
                self.assertEqual(result['reply'], '')
                self.assertTrue(result['veto'])

    def test_weighted_queries_cannot_receive_a_meal_clarification(self):
        from select_action import assess
        card = next(cards())
        for q in ['How much energy in 0.2 kg?', 'How many kcal for raw asparagus?',
                  'كم سعرة بكل ٣٠٠ غ؟', 'شو في بروتين؟', 'How long in the freezer?']:
            row = dict(question=q, lang='en', history=[], action='missing', answer='')
            result = assess(row, card, [0, 0, 0, 0, 1, 0])
            self.assertFalse(result['accepted'], q)

    def test_replay_requires_matching_predictions_and_count(self):
        from replay_actions import replay
        from select_action import assess
        card = next(cards())
        index = {(card['food'], 'en'): card}
        row = dict(food=card['food'], question='I have a bowl. How many calories?',
                   history=[], lang='en', action='missing', answer=render(card, 'missing'))
        saved = assess(row, card, [0, 0, 0, 0, 1, 0])
        self.assertTrue(saved['accepted'])
        with self.assertRaises(ValueError):
            replay(index, [row], [])
        with self.assertRaises(ValueError):
            replay(index, [row], [dict(saved, predicted='raw')])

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
