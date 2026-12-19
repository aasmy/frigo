import unittest

try:
    import numpy
except ImportError:
    numpy = None


@unittest.skipIf(numpy is None, 'Requires the data environment')
class TransferTests(unittest.TestCase):
    def test_fresh_prompt_groups_are_disjoint(self):
        from request_transfer import extra, challenge, prompts, reserve
        seen = set()
        for rows, expected in ((extra(), 240), (challenge(), 36), (prompts([]), 45)):
            rows = list(rows)
            self.assertEqual(len(rows), expected)
            reserve(rows, seen)
        with self.assertRaisesRegex(ValueError, 'repeated'):
            reserve(challenge(), seen)

    def test_contrast_requires_four_correct_decisions(self):
        from request_transfer import challenge, decisions, consistency
        rows = list(challenge())
        values = [1, -1] * 18
        results = decisions(rows, dict(en=values, ar=values), 0)
        self.assertEqual(consistency(results)['both'], 18)
        results[0]['ar'] = False
        results[3]['en'] = True
        self.assertEqual(consistency(results), dict(groups=18, en=17, ar=17, both=16))
        for invalid in (results[:-1], results[::-1], results[2:]):
            with self.assertRaises(ValueError):
                consistency(invalid)

    def test_only_tiny_score_drift_is_accepted(self):
        from request_transfer import reproduced
        saved = dict(id='1', ar=True, score_ar=.5)
        self.assertTrue(reproduced([dict(saved, score_ar=.5+1e-15)], [saved]))
        for changed in [dict(saved, ar=False), dict(saved, score_ar=.51), dict(saved, id='2')]:
            self.assertFalse(reproduced([changed], [saved]))
