import unittest

from held_delta import compare
from posttrain import grade


def scenario(lang, answer):
    return dict(lang=lang, topic='meal', answer=answer,
                messages=[dict(role='user', content='Choose an ingredient')])


class DeltaTests(unittest.TestCase):
    def test_adverse_transitions_are_visible_even_if_totals_hold(self):
        rows = [scenario('en', 'okra'), scenario('ar', 'بامية')]
        left = [grade(row, row['answer'], True, 128) for row in rows]
        right = [grade(row, 'a b a b a b', False, 128) for row in rows]
        left[1], right[1] = right[1], left[1]
        result = compare(rows, left, right, True)
        self.assertEqual(result['groups']['all']['exact_lost'], 1)
        self.assertEqual(result['groups']['all']['exact_gained'], 1)
        self.assertEqual(result['groups']['en-meal']['loop_introduced'], 1)
        self.assertEqual(result['groups']['ar-meal']['incomplete_removed'], 1)
        self.assertEqual(result['changes'][0]['previous'], 'okra')

    def test_target_free_cases_do_not_get_accuracy(self):
        row = scenario('en', '')
        before = grade(row, 'answer', False, 100)
        after = grade(row, 'answer', True, 100)
        report = compare([row], [before], [after], False)
        self.assertEqual(report['changes'][0]['events'], ['incomplete_removed'])
        self.assertEqual(report['groups']['all']['text_changed'], 0)
        with self.assertRaises(ValueError):
            compare([row], [before], [after], True)

    def test_changed_budget_and_missing_outputs_fail(self):
        row = scenario('ar', 'بامية')
        answer = grade(row, 'بامية', True, 128)
        with self.assertRaises(ValueError):
            compare([row], [answer], [dict(answer, budget=127)], True)
        with self.assertRaises(ValueError):
            compare([row], [], [answer], True)
