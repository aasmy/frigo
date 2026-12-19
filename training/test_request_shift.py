from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

try:
    import numpy
except ImportError:
    numpy = None


@unittest.skipIf(numpy is None, 'Requires the data environment')
class RequestShiftTests(unittest.TestCase):
    def test_reserved_pairs_cannot_enter_the_check(self):
        from request_shift import prompts, key
        pairs = list(prompts([]))
        self.assertEqual(len(pairs), 45)
        for lang in ('en', 'ar'):
            with self.assertRaisesRegex(ValueError, 'overlap'):
                list(prompts([key(pairs[-1][lang] + '!!!')]))

    def test_reports_unsupported_positives_separately(self):
        from request_shift import decisions, probe, prompts
        rows = list(prompts([]))
        perfect = [1 if r['intent'] == 'cooking_recipe' else -1 for r in rows]
        outputs = decisions(rows, {'en': perfect, 'ar': perfect}, 0)
        self.assertEqual(probe(outputs)['all']['both_correct'], 45)
        for row in outputs:
            if row['intent'] == 'nutrition':
                row['ar'] = True
            if row['expected']:
                row['en'] = False
        summary = probe(outputs)
        self.assertEqual(summary['new_topic_false_positives'], {'en': {}, 'ar': {'nutrition': 5}})
        self.assertEqual(summary['known']['ar']['false_positive'], 0)
        self.assertEqual(summary['known']['en']['missed'], 15)
        self.assertEqual(summary['all']['both_correct'], 25)

    def test_mismatched_source_rejected_before_scoring(self):
        from request_shift import run
        with TemporaryDirectory() as temp, patch('request_shift.check_files'):
            root = Path(temp)
            (root/'result.json').write_text('{"source": "other"}')
            (root/'manifest.json').write_text('{}')
            with self.assertRaisesRegex(ValueError, 'Different prompt source'):
                run(root, root, root/'out')
            self.assertFalse((root/'out').exists())
