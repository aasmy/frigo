import unittest

from seal_turns import conversations, exclude


class SealChecks(unittest.TestCase):
    def setUp(self):
        self.lines = [
            'weight|en|I weighed it.|It was 74 g.|I lost the reading.|How heavy?|74|unknown',
            'weight|ar|وزنته.|طلع ٧٤ غ.|ضاع الوزن.|قديش وزنه؟|74|غير معروف',
        ]

    def test_changes_only_one_user_turn(self):
        rows = conversations(self.lines)
        self.assertEqual(len(rows), 4)
        for a, b in (rows[:2], rows[2:]):
            self.assertEqual([i for i, pair in enumerate(zip(a['messages'], b['messages']))
                              if pair[0] != pair[1]], [3])
            self.assertTrue(b['missing'])

    def test_reject_missing_or_mismatched_translation(self):
        for lines in [self.lines[:1], self.lines[::-1], self.lines*2,
                      [self.lines[0], self.lines[1].replace('٧٤', '٧٣').replace('74', '73')]]:
            with self.assertRaises(ValueError):
                conversations(lines)

    def test_reject_unsupported_weight_or_item(self):
        for row in [self.lines[0].replace('74 g', '174 g'),
                    'stock|en|I bought apples.|Used them.|Kept them.|What remains?|pears|apples']:
            with self.assertRaises(ValueError):
                conversations([row, self.lines[1]])

    def test_overlap_in_earlier_turn_blocks_the_pair(self):
        rows = conversations(self.lines)
        exclude(rows, [])
        exclude(rows, [dict(messages=[dict(role='assistant', content='It was 74 g.')])])
        with self.assertRaises(ValueError):
            exclude(rows, [dict(messages=[dict(role='user', content='It was 74 g.')])])
