import unittest

from posttrain import grade
from revision_check import cases, result, verify


class RevisionTests(unittest.TestCase):
    def setUp(self):
        self.rows = list(cases())
        self.answers = [grade(r, r['answer'], True, 128) for r in self.rows]

    def test_paired_languages_and_requested_fields(self):
        report = result(self.rows, self.answers)
        self.assertEqual(len(report), 6)
        for group in report.values():
            self.assertEqual(group['both_strict'], 6)
            self.assertEqual(group['strict'], 12)
            self.assertEqual(group['identical'], 0)
        self.assertEqual(report['ar-weight']['missing_strict'], 6)

    def test_same_answer_and_guessed_weight_do_not_pass_both(self):
        for i, row in enumerate(self.rows):
            if row['side']:
                self.answers[i] = grade(row, self.rows[i-3]['answer'], True, 128)
        report = result(self.rows, self.answers)
        for group in report.values():
            self.assertEqual(group['both_strict'], 0)
            self.assertEqual(group['identical'], 6)
        self.assertEqual(report['ar-weight']['digits_when_missing'], 6)

    def test_changed_inputs_or_earlier_conversation_fail(self):
        with self.assertRaisesRegex(ValueError, 'Repeated'):
            verify(self.rows, [self.rows[:1]])
        with self.assertRaisesRegex(ValueError, 'Changed'):
            verify(self.rows[:-1], [])
        with self.assertRaises(ValueError):
            result(self.rows, self.answers[:-1])

    def test_arabic_digits_and_unfinished_text(self):
        for i, row in enumerate(self.rows):
            if row['lang'] == 'ar' and row['topic'] == 'weight' and row['side'] == 0:
                digits = row['answer'].translate(str.maketrans('0123456789', '٠١٢٣٤٥٦٧٨٩'))
                self.answers[i] = grade(row, digits, True, 128)
            if row['topic'] == 'stock':
                self.answers[i]['ended'] = False
        report = result(self.rows, self.answers)
        self.assertEqual(report['ar-weight']['both_strict'], 6)
        self.assertEqual(report['en-stock']['strict'], 0)
