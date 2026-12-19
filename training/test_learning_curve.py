from copy import deepcopy
import unittest

from learning_curve import SCORES, inspect


class LearningCurveTests(unittest.TestCase):
    config = dict(tokens_per_step=16, shape=dict(context=8))

    def setUp(self):
        self.parent = dict(scores=dict.fromkeys(SCORES, 3.0))
        self.rows = []
        for step, general in enumerate((3.0, 2.9, 3.1)):
            row = deepcopy(self.parent)
            row['scores']['dev-en-general'] = row['scores']['dev-ar-general'] = general
            row['scores']['dev-ar-chat'] += step/10
            row.update(step=step, seconds=step/2, tokens=16*step,
                       best_step=min(step, 1), best=2.9 if step else 3.0,
                       blocks={'train-en-food': step, 'train-ar-general': step})
            self.rows.append(row)

    def test_selection_and_regressions_are_separate(self):
        result = inspect(self.rows, self.parent, self.config)
        self.assertEqual(result['selected_step'], 1)
        self.assertEqual(result['latest_step'], 2)
        self.assertEqual(result['higher_loss'], ['dev-ar-chat'])
        self.assertAlmostEqual(result['selected_change']['dev-ar-chat'], 0.1)
        self.assertAlmostEqual(result['measurements'][-1]['change']['dev-ar-chat'], 0.2)

    def test_checks_counts_order_and_selection(self):
        for change in (dict(best=3.0), dict(best_step=2), dict(tokens=15),
                       dict(blocks={'train-en-food': 4}), dict(seconds=0)):
            rows = deepcopy(self.rows)
            rows[-1].update(change)
            with self.assertRaises(ValueError):
                inspect(rows, self.parent, self.config)
        for rows in ([], self.rows[1:], [*self.rows, self.rows[1]]):
            with self.assertRaises(ValueError):
                inspect(rows, self.parent, self.config)

    def test_fails_closed_on_changed_baseline_or_nonfinite_scores(self):
        for index, value in ((0, 3.1), (1, float('nan')), (2, float('inf'))):
            rows = deepcopy(self.rows)
            rows[index]['scores']['dev-ar-food'] = value
            with self.assertRaises(ValueError):
                inspect(rows, self.parent, self.config)
