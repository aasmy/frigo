import unittest

from history_course import scenarios, TEXT
from history_review import grouped


class ReviewTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rows = [r for s, r in scenarios(TEXT.read_text('utf-8-sig').splitlines())
                    if s == 'test' and r['topic'] == 'recall']
        cls.answers = [dict(lang=r['lang'], topic=r['topic'], reply=r['answer'], ended=True)
                       for r in cls.rows]

    def test_separates_recalled_and_unseen_targets(self):
        data = grouped(self.rows[:1], self.rows, self.answers)
        self.assertEqual(data['targets']['en-familiar']['rows'], 1)
        self.assertEqual(data['targets']['en-unseen']['rows'], 9)
        for lang in ('en', 'ar'):
            result = data['recall'][lang]
            self.assertEqual(result['both_exact'], 5)
            self.assertEqual(result['both_name_selection_only'], 5)
            self.assertEqual(result['same_reply'], 0)

    def test_naming_an_ingredient_is_not_a_complete_answer(self):
        rows = self.rows[:2]
        answers = [dict(a, reply=r['selected']) for r, a in zip(rows, self.answers)]
        def counts(items):
            return grouped([], rows, items)['recall']['en']
        self.assertEqual(counts(answers)['both_name_selection_only'], 1)
        self.assertEqual(counts(answers)['both_exact'], 0)
        self.assertEqual(counts([answers[0]]*2)['same_reply'], 1)
        for changed in [dict(answers[0], ended=False),
                        dict(answers[0], reply=' or '.join(r['selected'] for r in rows))]:
            self.assertEqual(counts([changed, answers[1]])['both_name_selection_only'], 0)

    def test_rejects_a_change_to_the_intervening_turn(self):
        row = self.rows[1]
        messages = row['messages'].copy()
        messages[3] = dict(messages[3], content='A different issue')
        with self.assertRaisesRegex(ValueError, 'Uncontrolled'):
            grouped([], [self.rows[0], dict(row, messages=messages)], self.answers[:2])
        with self.assertRaisesRegex(ValueError, 'Incomplete'):
            grouped([], self.rows[:1], self.answers[:1])
