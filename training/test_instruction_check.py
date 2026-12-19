import unittest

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
