import unittest
from copy import deepcopy

from market_check import ReadBack, audit_split
from market_course import PARTS, generate, phrases, vocabulary
from test_answer_spans import vocabulary as tokenizer


class ReadBackTests(unittest.TestCase):
    def setUp(self):
        bank = phrases()
        names = vocabulary()['train']
        self.readers = [ReadBack(bank, PARTS['train'][1], names, ar) for ar in (0, 1)]
        self.rows = list(generate('train', names, bank, 3))

    def test_reconstruct_all_roles_and_reject_reuse(self):
        blocked = set()
        self.assertEqual(audit_split(self.rows, self.readers, tokenizer(), blocked)['kitchens'], 3)
        with self.assertRaisesRegex(ValueError, 'protected'):
            audit_split(self.rows, self.readers, tokenizer(), blocked)

    def test_wrong_label_cannot_override_prompt(self):
        for idx in range(12):
            rows = deepcopy(self.rows)
            rows[idx]['answer'] = rows[idx ^ 1]['answer']
            with self.assertRaisesRegex(ValueError, 'metadata'):
                audit_split(rows, self.readers, tokenizer(), set())

    def test_incomplete_selection_history_and_false_confirmation(self):
        messages = self.rows[12]['messages']
        for i in (3, 5):
            with self.assertRaises(ValueError):
                self.readers[0](messages[:i]+messages[i+1:])
        invalid = deepcopy(messages)
        invalid[-2]['content'] = 'A third choice'
        with self.assertRaises(ValueError):
            self.readers[0](invalid)

    def test_wrong_language_and_unknown_pattern(self):
        messages = self.rows[0]['messages']
        with self.assertRaises(ValueError):
            self.readers[1](messages)
        messages[-1]['content'] = 'Answer freely.'
        with self.assertRaises(ValueError):
            self.readers[0](messages)
