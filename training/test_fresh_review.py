from argparse import Namespace
from pathlib import Path
import tempfile
import unittest

from fresh_review import score, verify
from posttrain import grade
from seal_turns import conversations


class FreshChecks(unittest.TestCase):
    def setUp(self):
        self.rows = conversations([
            'weight|en|A note.|It says 74 g.|Nothing there.|What weight?|74|unknown',
            'weight|ar|ملاحظة.|وزنه ٧٤ غ.|ما في شي.|كم غرام؟|74|غير معروف',
        ])
        self.replies = [grade(r, r['answer'], True, 128) for r in self.rows]

    def test_normalized_digits_and_familiar_targets(self):
        self.replies[2]['reply'] = '٧٤؟'
        report = score(self.rows, self.replies, [0, 2])
        self.assertEqual(report['all']['both'], 2)
        self.assertEqual(report['familiar']['strict'], 2)
        self.assertEqual(report['unfamiliar']['missing_strict'], 2)

    def test_stops_and_incorrect_claims(self):
        self.replies[0]['ended'] = False
        self.replies[3]['reply'] = '٧٤'
        report = score(self.rows, self.replies, [])['all']
        self.assertEqual(report['both'], 0)
        self.assertEqual(report['identical'], 1)
        self.assertEqual(report['digits_if_missing'], 1)
        self.assertEqual(report['incomplete'], 1)

    def test_missing_rows_and_reduced_budget_fail(self):
        with self.assertRaises(ValueError):
            score(self.rows[:-1], self.replies[:-1], [])
        self.replies[1]['budget'] = 100
        with self.assertRaises(ValueError):
            score(self.rows, self.replies, [])

    def test_reject_changed_manifest_before_inference(self):
        with tempfile.TemporaryDirectory() as folder:
            panel = Path(folder)
            (panel/'manifest.json').write_text('{}')
            with self.assertRaisesRegex(ValueError, 'manifest'):
                verify(Namespace(panel=panel, signature='changed'))
