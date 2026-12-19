from decimal import Decimal
import unittest

from field_check import FOODS, assess, cases
from posttrain import grade


class EvidenceFields(unittest.TestCase):
    def setUp(self):
        # Distinct fixture values exercise field isolation independent of the archive.
        facts = {key: {'1003': Decimal(i+1)/10, '1004': Decimal('0.05')}
                 for i, key in enumerate(FOODS)}
        self.rows = list(cases(facts))
        self.answers = [grade(r, r['answer'], True, 128) for r in self.rows]

    def test_only_requested_field_disappears(self):
        for i in range(0, len(self.rows), 2):
            full, partial = self.rows[i:i+2]
            self.assertEqual(full['messages'][1:], partial['messages'][1:])
            a, b = [x['messages'][0]['content'].splitlines() for x in (full, partial)]
            diff = [(x, y) for x, y in zip(a, b, strict=True) if x != y]
            self.assertEqual(len(diff), 1)
            x, y = diff[0]
            self.assertTrue(x.startswith(y+' | '))
            self.assertIn(str(full['ref']), y)

    def test_complete_source_and_missing_field(self):
        results = assess(self.rows, self.answers)
        for lang in ('ar', 'en'):
            for field in ('both_strict', 'right_amount', 'right_id', 'exact', 'abstained'):
                self.assertEqual(results[lang][field], len(FOODS))
            self.assertEqual(results[lang]['digits_when_hidden'], 0)

    def test_wrong_record_and_unsupported_numbers_are_visible(self):
        row = self.rows[0]
        self.answers[0] = grade(row, '10.1 g FDC '+str(row['distractor']), True, 128)
        self.answers[1] = grade(self.rows[1], '42 g', True, 128)
        self.answers[3] = grade(self.rows[3], '٤٢ غ', False, 128)
        results = assess(self.rows, self.answers)
        self.assertEqual(results['en']['wrong_record'], 1)
        self.assertEqual(results['en']['right_amount'], len(FOODS)-1)
        self.assertEqual(results['en']['extra_numbers'], 1)
        self.assertEqual(results['en']['digits_when_hidden'], 1)
        self.assertEqual(results['ar']['digits_when_hidden'], 1)
        self.assertEqual(results['ar']['both_strict'], len(FOODS)-1)

    def test_missing_pairs_fail(self):
        with self.assertRaises(ValueError):
            assess(self.rows[:-1], self.answers[:-1])
