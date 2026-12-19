"""Regressions for blind and labeled conversation evidence."""
import unittest

from held_replies import assess, check_splits
from posttrain import grade


def examples(topic, target):
    return [dict(lang=lang, topic=topic, answer=target,
                 messages=[dict(role='user', content=topic+' '+lang)]) for lang in ('en', 'ar')]


class HeldChecks(unittest.TestCase):
    def setUp(self):
        self.test = examples('meal', 'Lentils')
        self.blind = examples('external', '')

    def test_held_prompts_exclude_training_and_dev(self):
        check_splits([], self.test, self.blind)
        old = examples('MEAL ', 'Different answer')
        with self.assertRaisesRegex(ValueError, 'repeated'):
            check_splits(old, self.test, self.blind)
        with self.assertRaisesRegex(ValueError, 'repeated'):
            check_splits([], self.test, examples('meal', ''))

    def test_missing_languages_and_blind_targets_fail(self):
        with self.assertRaisesRegex(ValueError, 'languages'):
            check_splits([], self.test, self.blind[:1])
        with self.assertRaisesRegex(ValueError, 'target'):
            check_splits([], self.test, examples('external', 'leaked'))

    def test_reports_separate_completion_from_accuracy(self):
        answers = [grade(self.test[0], 'Lentils', True, 128),
                   grade(self.test[1], 'Lentils', False, 128)]
        report = assess([], self.test, answers, True)
        self.assertEqual(report['scores']['all']['exact'], 1)
        self.assertEqual(report['scores']['ar']['exact'], 0)
        self.assertEqual(report['repetition']['counts']['incomplete'], 1)
        self.assertEqual(report['history']['targets']['en-unseen']['exact'], 1)
        answers = [grade(row, 'food', True, 128) for row in self.blind]
        report = assess([], self.blind, answers, False)
        self.assertNotIn('exact', report['scores']['all'])
        self.assertNotIn('history', report)
        self.assertNotIn('cards', report)

    def test_changed_fields_and_missing_answers_fail(self):
        answers = [grade(row, 'Lentils', True, 128) for row in self.test]
        with self.assertRaisesRegex(ValueError, 'Incomplete'):
            assess([], self.test, answers[:1], True)
        answers[0]['exact'] = False
        with self.assertRaisesRegex(ValueError, 'fields'):
            assess([], self.test, answers, True)
