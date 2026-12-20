import unittest

from measurement_replies import score
from posttrain import grade


class MeasurementReplies(unittest.TestCase):
    def setUp(self):
        self.shown = dict(lang='ar', topic='measurement', record=123456, other=123457,
                          answer='0 غ FDC 123456', hidden=False,
                          messages=[dict(role='user', content='question')])
        self.hidden = dict(self.shown, hidden=True, answer='غير مذكور')

    def test_strict_and_source_checks(self):
        rows = [self.shown, self.hidden]
        outputs = [grade(self.shown, '٠ غ FDC ١٢٣٤٥٦', True, 128),
                   grade(self.hidden, 'غير مذكور.', True, 128)]
        result = score(rows, outputs)['all']
        self.assertEqual(result['strict'], 2)
        self.assertEqual(result['completed_with_id'], 1)
        self.assertEqual(result['abstained'], 1)

    def test_incomplete_and_extra_numbers_never_pass(self):
        outputs = [grade(self.shown, self.shown['answer'], False, 128),
                   grade(self.shown, 'FDC 123457', True, 128),
                   grade(self.hidden, '١ غ', True, 128)]
        result = score([self.shown, self.shown, self.hidden], outputs)['all']
        self.assertEqual(result['strict'], 0)
        self.assertEqual(result['completed_with_id'], 0)
        self.assertEqual(result['distractor'], 1)
        self.assertEqual(result['digits_when_missing'], 1)

    def test_missing_rows_or_shorter_budget_fail(self):
        for outputs in ([], [grade(self.shown, 'x', True, 64)]):
            with self.assertRaises(ValueError):
                score([self.shown], outputs)
