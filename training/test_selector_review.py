from pathlib import Path
import tempfile
import unittest

from selector_review import variant, frozen


class SelectorReviewTests(unittest.TestCase):
    def setUp(self):
        self.data = ('How much protein is listed for A?', 0, [
            ('A', 'protein', '1 g FDC 111111'), ('A', 'fat', '2 g FDC 111111'),
            ('B', 'protein', '3 g FDC 222222'), ('B', 'fat', '4 g FDC 222222')])

    def test_reversed_labels_follow_the_same_source(self):
        for slot in range(4):
            gold = self.data[2][slot][2]
            data, text, new = variant(self.data, gold, slot, 'reverse')
            self.assertEqual(text, data[2][new][2])
            self.assertEqual(text, gold)
        self.assertEqual(variant(self.data, 'unavailable', 4, 'reverse')[2], 4)

    def test_values_are_changed_without_changing_source(self):
        for mode in ['zero', 'replace']:
            data, gold, target = variant(self.data, self.data[2][0][2], 0, mode)
            self.assertNotEqual(gold, self.data[2][0][2])
            self.assertEqual(gold, data[2][target][2])
            self.assertTrue(gold.endswith('g FDC 111111'))
            self.assertEqual(variant(self.data, 'unavailable', 4, mode)[1], 'unavailable')

    def test_missing_tag_and_unsupported_field_must_decline(self):
        for mode in ['unsupported', 'ambiguous']:
            data, gold, target = variant(self.data, '1 g FDC 111111', 0, mode)
            self.assertEqual((gold, target), ('unavailable', 4))
            self.assertEqual(data[2], self.data[2])

    def test_different_report_cannot_load_weights(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)
            (path/'report.json').write_text('{}')
            with self.assertRaisesRegex(ValueError, 'report'):
                frozen(path, 'wrong', None)
