import unittest

from fresh_delta import changes


class ChangesTests(unittest.TestCase):
    def setUp(self):
        self.rows = [dict(lang='en', topic='stock', pair=0, side=i, answer=a)
                     for i, a in enumerate(('pear', 'lime'))]

    def test_reply_equality_is_not_correctness(self):
        before = [dict(reply='Pear.'), dict(reply='onion')]
        after = [dict(reply='onion'), dict(reply='onion!')]
        result = changes(self.rows, before, after)
        self.assertEqual(result['all']['different_to_same'], 1)
        self.assertEqual(result['en-stock']['unchanged_replies'], 1)
        self.assertEqual(changes(self.rows, after, before)['all']['same_to_different'], 1)

    def test_missing_or_duplicate_alternatives_are_invalid(self):
        for rows in [self.rows[:1], self.rows[:1]*2, [self.rows[0], dict(self.rows[1], answer='Pear.')]]:
            replies = [dict(reply='test')]*len(rows)
            with self.assertRaises(ValueError):
                changes(rows, replies, replies)
