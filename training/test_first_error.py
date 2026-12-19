import unittest
from unittest.mock import Mock

import torch

from first_error import summarize, trace


def scores(index):
    result = torch.zeros(1, 1, 10)
    result[0, 0, index] = 2.
    return result


class FirstError(unittest.TestCase):
    def test_full_match_uses_only_greedy_prefix(self):
        prefix = Mock()
        prefix.advance.side_effect = [scores(i) for i in (6, 7, 1)]
        self.assertIsNone(trace(prefix, [3, 9, 4], [6, 7, 1]))
        self.assertEqual([c.args[0] for c in prefix.advance.call_args_list], [[3, 9, 4], [6], [7]])

    def test_does_not_force_past_first_mismatch(self):
        prefix = Mock()
        first = scores(1)
        first[0, 0, 8] = 1.
        prefix.advance.return_value = first
        event = trace(prefix, [4], [6, 7, 1])
        self.assertEqual(event['position'], 0)
        self.assertTrue(event['premature_stop'])
        self.assertEqual((event['rank'], event['gap']), (3, 2.))
        prefix.advance.assert_called_once()

    def test_stop_confusion_and_tie_are_distinct(self):
        prefix = Mock()
        prefix.advance.side_effect = [scores(6), scores(7)]
        late = trace(prefix, [4], [6, 1])
        prefix.advance.side_effect = [scores(5)+scores(7)]
        first = trace(prefix, [4], [7, 1])
        self.assertTrue(first['tied'])
        reports = summarize([dict(group='en', departure=e) for e in (None, late, first)])
        row = reports['en']
        self.assertEqual((row['first'], row['later'], row['matched'], row['missed_stop']), (1, 1, 1, 1))

    def test_invalid_target_and_nonfinite_scores(self):
        prefix = Mock()
        prefix.advance.return_value = torch.full((1, 1, 10), float('nan'))
        for target in ([1], [2, 1], [6], [6, 1]):
            with self.assertRaises(ValueError):
                trace(prefix, [4], target)
