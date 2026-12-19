import unittest

from course_audit import overlap, record, summary
from dialogues import example


class CourseAuditTests(unittest.TestCase):
    def setUp(self):
        self.case = example('en', 'meal', 'Now what?', 'Serve.', history=('Rinse?', 'Yes.'))
        self.encoded = ([3, 4, 8, 1], [-100, -100, 8, 1])
        self.item = record(self.case, self.encoded)

    def test_counts_supervision_separately_from_context(self):
        result = summary([self.item, self.item, dict(self.item, answer='wait')])
        self.assertEqual(result['target_tokens'], 6)
        self.assertEqual(result['prompt_tokens'], 6)
        self.assertEqual(result['history'], 3)
        self.assertEqual(result['two_or_more_priors'], 0)
        self.assertEqual(result['unique_answers'], 2)
        self.assertEqual(result['max_frequency'], 2)
        self.assertEqual(result['unique_questions'], 1)

    def test_history_overlap_and_reference_reuse_are_different(self):
        extra = example('en', 'meal', ' RINSE? ', 'Serve.')
        blind = example('en', 'meal', 'Next?', '')
        result = overlap([self.item], [self.case, extra, blind])
        self.assertEqual(result['same_final_question'], 1)
        self.assertEqual(result['question_in_prior_only'], 1)
        self.assertEqual(result['with_reference'], 2)
        self.assertEqual(result['familiar_references'], 2)

    def test_malformed_masks_and_missing_turns_fail_closed(self):
        with self.assertRaisesRegex(ValueError, 'mask'):
            record(self.case, (self.encoded[0], [-100, 4, -100, 1]))
        with self.assertRaisesRegex(ValueError, 'dialogue'):
            record(dict(self.case, messages=self.case['messages'][:-1]), self.encoded)
