import unittest

from dialogue_loss import summarize, turns, windows


class DialogueLossTests(unittest.TestCase):
    def test_resets_context_and_masks_question_per_turn(self):
        one = [3, 9, 1, 4, 8, 7, 1]
        two = [3, 6, 7, 8, 1, 4, 9, 1]
        self.assertEqual(list(turns(one+two)), [(one, 4), (two, 6)])
        for invalid in [[], one[:-1], [3, 1, 4, 9, 1], [3, 9, 1, 4, 1], [3, 1, 9, 4, 8, 1]]:
            with self.assertRaises(ValueError):
                list(turns(invalid))

    def test_all_answer_positions_scored_exactly_once(self):
        for length, cut in [(570, 60), (570, 530), (512, 78), (513, 510), (1970, 100)]:
            ids = list(range(length))
            actual = []
            for part, start in windows(ids, cut, 512):
                self.assertLessEqual(len(part), 513)
                self.assertGreaterEqual(start, 1)
                actual.extend(part[start:])
            self.assertEqual(actual, ids[cut:])

    def test_token_and_turn_averages_can_disagree(self):
        stats = summarize([dict(tokens=3, change=-1), dict(tokens=20, change=.4)])
        self.assertEqual(stats['improved'], 1)
        self.assertLess(stats['mean'], 0)
        self.assertGreater(stats['per_token'], 0)
        with self.assertRaises(ValueError):
            summarize([dict(tokens=3, change=float('nan'))])
