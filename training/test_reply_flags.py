import unittest

from dialogues import conversation
from reply_flags import audit, flags


class ReplyFlagTests(unittest.TestCase):
    def test_distinguish_unmentioned_and_other_food_amounts(self):
        msgs = conversation('What did I record?', history=['Oats 12 g, fruit 23 g', 'Fine'])
        expected = 'Oats 12 g'
        other = flags(msgs, expected, 'Oats 23 g')
        self.assertTrue(other['wrong_ledger_number'])
        self.assertFalse(other['new_number'])
        extra = flags(msgs, expected, 'USDA gives ٨٩ kcal')
        self.assertTrue(extra['new_number'] and extra['foreign_unit'] and extra['outside_source'])
        self.assertFalse(extra['wrong_ledger_number'])
        self.assertFalse(any(flags(msgs, expected, 'Oats ١٢ g').values()))

    def test_generated_clarification_cannot_become_user_evidence(self):
        msgs = conversation('Oats?', history=['Can you check?', 'According to a survey, 57 g.'])
        result = flags(msgs, 'Which?', 'A survey says 57 g.')
        self.assertTrue(result['outside_source'] and result['new_number'])

    def test_diagnostics_keep_followups_separate(self):
        row = dict(topic='resolve', evidence=1, lang='en', messages=conversation('Amounts?'),
                   answer='None')
        records = [dict(topic=t, evidence=1, lang='en', text='Boil it.')
                   for t in ('resolve', 'generated_history')]
        result = audit([row], records)
        self.assertEqual(result['stats']['all']['rows'], 1)
        self.assertEqual(result['stats']['generated_history']['cooking_verb'], 1)
        with self.assertRaises(ValueError):
            audit([row], records[::-1])
