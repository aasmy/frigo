import unittest
from pathlib import Path

from notebook_audit import distribution, reviewed
from notebook_course import generate
from pantry_course import FILE, cards


class NotebookAuditTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        lines = Path(__file__).with_name(FILE).read_text('utf-8-sig').splitlines()
        cls.batch = list(generate(cards(lines)))

    def test_only_the_exact_batch_passes(self):
        self.assertTrue(reviewed(self.batch))
        self.assertFalse(reviewed(self.batch[:-1]))
        self.assertFalse(reviewed(self.batch[::-1]))
        altered = [dict(self.batch[0], answer='different'), *self.batch[1:]]
        self.assertFalse(reviewed(altered))

    def test_positions_and_missing_weights_are_balanced_across_languages(self):
        stats = distribution(self.batch)['counts']
        for topic in ('remaining', 'latest'):
            for i in range(3):
                suffix = f'-{topic}-position-{i}'
                self.assertEqual(stats['ar'+suffix], stats['en'+suffix])
                self.assertGreater(stats['ar'+suffix], 75)
        for language in ('en', 'ar'):
            key = language+'-recorded'
            self.assertEqual(stats[key], 320)
            self.assertEqual(stats[key+'-missing'], 160)

    def test_invalid_weight_fails(self):
        row = next(r for r in self.batch if r['topic'] == 'recorded')
        with self.assertRaises(ValueError):
            distribution([dict(row, answer='1.4 kg')])
