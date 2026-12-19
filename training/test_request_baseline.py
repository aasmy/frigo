import unittest

try:
    import numpy
    import pyarrow
except ImportError:
    numpy = None


@unittest.skipIf(numpy is None, 'Requires the data environment')
class RequestTests(unittest.TestCase):
    def test_features_are_learned_from_training_only(self):
        from request_baseline import fit, scores
        rows = [dict(en='make a pie', ar='حضر فطيرة', intent='cooking_recipe'),
                dict(en='make a salad', ar='حضر سلطة', intent='cooking_recipe'),
                dict(en='buy a cake', ar='اشتري كيك', intent='takeaway_order'),
                dict(en='buy a drink', ar='اشتري عصير', intent='takeaway_order')]
        vocab, weights = fit(rows)
        unseen = scores([dict(en='zzzz', ar='ظظظظ')], vocab, weights)
        self.assertEqual(unseen, {'en': [0.0], 'ar': [0.0]})
        self.assertNotIn('zz', vocab)
        self.assertNotIn('ظظ', vocab)
        for values in scores(rows, vocab, weights).values():
            self.assertEqual([v > 0 for v in values], [True, True, False, False])

    def test_count_misses_and_disagreements_independently(self):
        from request_baseline import decisions, report, choose
        rows = [dict(id='1', intent='cooking_recipe'), dict(id='2', intent='takeaway_query'),
                dict(id='3', intent='takeaway_order'), dict(id='4', intent='cooking_recipe')]
        predictions = {'en': [1, -1, -1, -1], 'ar': [1, 1, -1, -1]}
        self.assertEqual(choose(rows, predictions), 0)
        result = report(decisions(rows, predictions, 0))
        self.assertEqual(result['en']['missed'], 1)
        self.assertEqual(result['ar']['errors_by_intent'], {'takeaway_query': 1})
        self.assertEqual(result['disagreement'], 1)
        self.assertEqual(result['both_correct'], 2)
        self.assertEqual(result['ar']['balanced_accuracy'], .5)
        with self.assertRaises(ValueError):
            decisions(rows[1:], predictions, 0)

    def test_empty_and_single_class_inputs_are_rejected_for_evaluation(self):
        from request_baseline import report, fit
        with self.assertRaises(ValueError):
            fit([])
        with self.assertRaises(ValueError):
            report([dict(en=True, ar=True, expected=True)])
