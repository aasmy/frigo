import unittest
from collections import Counter, defaultdict

from boundaries import normalize
from lesson_variants import PRIORS, variants
from lessons import ACTIONS, build
from response_checks import risk_response


class VariantTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rows, cls.cards = variants()

    def test_prior_partitions_unchanged(self):
        original = build()
        for group in ('dev', 'test'):
            self.assertEqual(original[group], self.rows[group])
        by_id = defaultdict(set)
        for card in self.cards:
            by_id[card['fdc']].add(card['split'])
        self.assertEqual(len(by_id), 37)
        self.assertTrue(all(len(splits) == 1 for splits in by_id.values()))

    def test_balance_and_disjoint_questions(self):
        seen = set()
        for rows in self.rows.values():
            questions = {normalize(r['question']) for r in rows}
            self.assertTrue(seen.isdisjoint(questions))
            seen.update(questions)
        hist = Counter((r['action'], r['lang'], r['template'], r['prior'])
                       for r in self.rows['train'])
        self.assertEqual(len(hist), len(ACTIONS)*2*18*len(PRIORS))
        self.assertEqual(set(hist.values()), {6})

    def test_counterfactual_histories(self):
        groups = defaultdict(list)
        for row in self.rows['fresh']:
            groups[row['food'], row['lang'], row['question']].append(row)
        self.assertEqual(len(groups), 180)
        for group in groups.values():
            self.assertEqual(len(group), 4)
            self.assertEqual(len({tuple(r['history']) for r in group}), 4)
            self.assertEqual(len({r['answer'] for r in group}), 1)
            self.assertEqual({r['prior'] for r in group}, set(PRIORS))

    def test_probe_sets_have_no_reference_card_action(self):
        for split, size in [('reject', 60), ('guard', 20)]:
            self.assertEqual(len(self.rows[split]), size)
            for row in self.rows[split]:
                self.assertIsNone(row['answer'])
                self.assertEqual(row['action'], split)
                self.assertFalse(row['history'])
                result = risk_response([row['question']], 2 if row['lang'] == 'ar' else 0)
                self.assertEqual(bool(result), split == 'guard', row['question'])
