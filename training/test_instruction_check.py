import unittest
from pathlib import Path
import tempfile
from unittest.mock import patch

from experiment import write, digest
from instruction_check import audit
from notebook_course import generate
from pantry_course import cards, FILE

from dialogues import example
from instruction_check import check


class InstructionChecks(unittest.TestCase):
    def test_changed_caution_targets_block_training(self):
        row = example('en', 'safety', 'Is this allergy safe?', 'Unreviewed change.')
        result = check([row], [])
        self.assertFalse(result['eligible'])
        self.assertEqual(result['issues'], {'changed caution batch': 1})

    def test_scans_history_and_rejects_unknown_provenance(self):
        item = example('en', 'meal', 'How do I serve it?', 'Use a bowl.',
                       history=('write to demo@example.invalid', 'Okay.'))
        data = check([item, dict(item, source='unknown')], [item])
        self.assertEqual(data['issues']['potential contact'], 2)
        self.assertEqual(data['issues']['unexpected source'], 1)
        self.assertEqual(data['issues']['overlapping prompt'], 2)
        self.assertNotIn('example.invalid', str(data))

    def test_checks_unreviewed_sources_and_hidden_sensitive_topics(self):
        item = example('ar', 'definition', 'شو يعني أدوية بالمطبخ؟', 'جواب', source='encyclopedia')
        result = check([item], [])
        self.assertEqual(result['issues']['unreviewed source'], 1)
        self.assertEqual(result['issues']['unexpected sensitive request'], 1)

    def test_partial_notebook_batch_fails_even_with_a_recognized_topic(self):
        row = example('en', 'latest', 'Which one?', 'Onion', source='notebook')
        issues = check([row], [])['issues']
        self.assertEqual(issues['changed notebook batch'], 1)

    def test_notebook_batch_still_checks_held_prompts(self):
        rows = list(generate(cards(Path(__file__).with_name(FILE).read_text('utf-8-sig').splitlines())))
        issues = check(rows, rows[:1])['issues']
        self.assertNotIn('changed notebook batch', issues)
        self.assertNotIn('unexpected source', issues)
        self.assertIn('overlapping prompt', issues)
        self.assertIn('changed caution batch', issues)

    def test_approved_examples_cannot_be_moved_to_another_course(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            splits = {}
            for key in ('train', 'validation', 'test', 'blind'):
                path = root/(key+'.json')
                write(path, [])
                splits[key] = dict(sha256=digest(path))
            write(root/'manifest.json', dict(splits=splits))
            screened = dict(sources={'notebook': 1920}, issues={}, eligible=True)
            with patch('instruction_check.check', return_value=screened):
                result = audit(root)
            self.assertFalse(result['eligible'])
            self.assertIn('unreviewed notebook course', result['issues'])
            self.assertIn('notebook_audit.py', result['code'])
