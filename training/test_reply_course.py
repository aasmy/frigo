import unittest
from collections import Counter

from answer_fields import numbers
from market_course import generate, phrases, vocabulary
from reply_course import lessons


class ReplyTests(unittest.TestCase):
    def setUp(self):
        self.rows = list(generate('train', vocabulary()['train'], phrases(), 4))
        self.dialogues = list(lessons(self.rows, 'train'))

    def test_equal_language_and_task_counts(self):
        counts = Counter((r['lang'], r['topic']) for r in self.dialogues)
        self.assertEqual(len(counts), 10)
        self.assertEqual(set(counts.values()), {8})
        self.assertEqual(self.dialogues, list(lessons(self.rows, 'train')))

    def test_clarification_precedes_answer(self):
        for i, row in enumerate(self.dialogues):
            if row['topic'] != 'clarify':
                continue
            direct, resolved = self.dialogues[i-1], self.dialogues[i+1]
            self.assertEqual(row['messages'][:-1], direct['messages'][:-1])
            self.assertEqual(resolved['messages'][:-2], row['messages'])
            self.assertEqual(resolved['messages'][-2], dict(role='assistant', content=row['answer']))
            self.assertEqual(direct['answer'], resolved['answer'])
            self.assertFalse(numbers(row['answer']))
            self.assertTrue(any(c in row['answer'] for c in '?؟'))

    def test_no_weight_when_not_present(self):
        for row in self.dialogues:
            if row['topic'] in ('weight', 'resolve'):
                original = self.rows[row['evidence']]
                self.assertEqual(numbers(row['answer']), numbers(original['answer']))
                self.assertEqual(row['missing'], row['answer'].endswith(('?', '؟')))

    def test_reject_unverified_source_answer(self):
        self.rows[0]['answer'] = 'different'
        with self.assertRaises(ValueError):
            list(lessons(self.rows, 'train'))
