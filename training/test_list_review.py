import unittest

from list_checks import cases
from list_review import classify, report


class ListReviewTests(unittest.TestCase):
    def setUp(self):
        data = dict(en=('Dip', ['beans', 'garlic', 'lemon']),
                    ar=('غموس', ['فول', 'ثوم', 'ليمون']))
        self.rows = list(cases(9, data))
        self.replies = [dict(lang=r['lang'], topic=r['topic'], ended=True, reply=r['answer'])
                        for r in self.rows]

    def test_counts_empty_and_missing_lists_separately(self):
        self.assertEqual(report(self.rows, self.replies)['both'], 4)
        self.replies[0]['reply'] = 'BEANS'
        self.replies[-1]['reply'] = 'ثوم'
        result = report(self.rows, self.replies)
        self.assertEqual(result['both'], 3)
        self.assertEqual(result['groups']['ar-complete']['already_owned'], 1)
        self.assertEqual(result['groups']['en-missing']['match'], 3)
        self.assertEqual(result['groups']['en-missing']['strict'], 2)

    def test_reports_off_list_and_incomplete_without_inventing_a_grade(self):
        row, reply = self.rows[0], self.replies[0]
        for value, group in [('salt', 'other'), ('garlic', 'already_owned'),
                             ('Nothing', 'missed'), ('', 'incomplete')]:
            self.assertEqual(classify(row, dict(reply, reply=value)), group)
        self.assertEqual(classify(row, dict(reply, ended=False)), 'incomplete')

    def test_missing_or_repeated_translation_invalidates_audit(self):
        for rows, answers in [(self.rows[:-1], self.replies[:-1]), (self.rows*2, self.replies*2)]:
            with self.assertRaises(ValueError):
                report(rows, answers)
