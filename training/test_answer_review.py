import unittest

from answer_course import grounded
from answer_review import grade_cases


class AnswerReviewTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rows = grounded()['test']
        cls.targets = [dict(reply=row['answer'], topic=row['topic'], lang=row['lang'], ended=True)
                       for row in cls.rows]

    def test_references_pass_as_a_pair(self):
        summary = grade_cases(self.rows, self.targets)
        self.assertEqual(summary['pairs'], 10)
        self.assertEqual(summary['outcomes'], {'both_exact': 10})
        for task in summary['tasks'].values():
            self.assertEqual(task['exact'], task['count'])
            self.assertEqual(task['unexpected_numbers'], 0)

    def test_echoes_incomplete_and_additions_are_not_exact(self):
        raw = next(i for i, row in enumerate(self.rows) if row['topic'] == 'card_raw')
        for text, ended in [(self.rows[raw]['messages'][0]['content'], True),
                            (self.targets[raw]['reply'], False),
                            (self.targets[raw]['reply']+' ١٠', True)]:
            result = grade_cases([self.rows[raw]], [dict(self.targets[raw], reply=text, ended=ended)])
            self.assertEqual(result['tasks']['card_raw']['exact'], 0)
        self.assertEqual(result['tasks']['card_raw']['unexpected_numbers'], 1)

    def test_ignoring_the_prior_turn_fails_the_pair(self):
        rows, replies = self.rows[-2:], self.targets[-2:]
        summary = grade_cases(rows, [replies[0]]*2)
        self.assertEqual(summary['outcomes'], {'same_reply': 1})
        result = grade_cases(rows, [replies[0], dict(replies[1], ended=False)])
        self.assertEqual(result['outcomes'], {'one_exact': 1})
        with self.assertRaises(ValueError):
            grade_cases(rows[:1], replies[:1])
        with self.assertRaises(ValueError):
            grade_cases([rows[0]]*2, replies)
        with self.assertRaises(ValueError):
            grade_cases(rows, replies[:1])
