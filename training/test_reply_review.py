import unittest

from reply_review import follow_up, measure


class ReplyReviewTests(unittest.TestCase):
    def test_full_reply_needs_correct_food_and_amount(self):
        fields = dict(item='lentils', amount='19')
        target = 'You recorded 19 g of lentils.'
        for text, ended in [('You recorded 19 g of rice.', True),
                            ('You recorded 90 g of lentils.', True), (target, False)]:
            result = measure(target, fields, 'weight', [target], 'How much?', (text, ended, 128))
            self.assertFalse(result['pattern_match'])
        result = measure(target, fields, 'weight', [target], 'How much?', (target, True, 128))
        self.assertTrue(result['pattern_match'] and result['same_amount'])

    def test_numbers_for_missing_measurements(self):
        result = measure('ما في وزن.', dict(item='جزر'), 'missing', ['ما في وزن.'],
                         'شو وزنه؟', ('وزن جزر ٥٠ غ', True, 128))
        self.assertTrue(result['digits_when_missing'] and result['unexpected_digits'])

    def test_resolution_replaces_only_the_previous_answer(self):
        row = dict(topic='resolve', evidence=9, messages=[dict(role='assistant', content='Which?'),
                                                         dict(role='user', content='Rice.')])
        last = dict(topic='clarify', evidence=9, text='Which one?')
        changed = follow_up(row, last)
        self.assertEqual(changed[0]['content'], last['text'])
        self.assertEqual(changed[1], row['messages'][1])
        self.assertEqual(row['messages'][0]['content'], 'Which?')
        with self.assertRaises(ValueError):
            follow_up(row, dict(last, evidence=8))
