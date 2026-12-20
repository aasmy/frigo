import unittest

from number_confidence import assess, calibrate, margin


class MarginTests(unittest.TestCase):
    def test_repeated_normalized_number_is_one_answer(self):
        self.assertEqual(margin([4., 3.9, 2.], ['15', '١٥', '30']), ('15', 2.))
        self.assertEqual(margin([5., 0.], ['١', '1']), ('١', 0.))
        with self.assertRaises(ValueError):
            margin([float('nan')], ['3'])

    def test_ties_are_withheld_and_do_not_count_as_correct(self):
        missing = dict(topic='weight', lang='en', answer='unknown', side=1)
        visible = dict(missing, side=0, answer='4')
        rows = [missing, missing, visible, visible]
        values = [('2', 1.), ('unknown', 0.), ('4', 1.), ('4', 1.01)]
        cutoff = calibrate(rows, values)
        self.assertEqual(cutoff, 1.)
        stats = assess(rows, values, cutoff)['all']
        self.assertEqual(stats['digits_before'], 1)
        self.assertEqual(stats['digits_after'], 0)
        self.assertEqual(stats['retained'], 2)
        self.assertEqual(stats['correct_kept'], 2)
        self.assertEqual(stats['visible_correct_after'], 1)
        self.assertEqual(stats['correct_numbers_lost'], 1)
        self.assertEqual(assess([missing], [('٨', 5.)], cutoff)['all']['digits_after'], 1)

    def test_explicit_missing_overrides_pair_position(self):
        row = dict(topic='weight', lang='ar', side=1, missing=False, answer='١١')
        with self.assertRaises(ValueError):
            calibrate([row], [('١٥', 2.)])
        stats = assess([row], [('١٥', 2.)], 0.)['all']
        self.assertEqual(stats['visible'], 1)
        self.assertEqual(stats['wrong_numbers_kept'], 1)
