from collections import Counter
from decimal import Decimal
import unittest

from course import boundaries, comparisons, stock_rows
from survey import Food


class CourseTests(unittest.TestCase):
    def test_language_balance_and_updated_inventory(self):
        for lang in range(3):
            turns = list(stock_rows(lang))
            self.assertEqual(Counter(row['topic'] for row in turns), {'meal': 25, 'revision': 25})
            self.assertEqual(len(list(boundaries(lang))), 30)
            for first, follow in zip(turns[::2], turns[1::2]):
                self.assertEqual(first['messages'], follow['messages'][:2])
                self.assertEqual(follow['messages'][2]['content'], first['answer'])
                self.assertNotEqual(first['answer'], follow['answer'])

    def test_survey_families_never_cross_evaluation_boundaries(self):
        foods = {str(i): Food(str(i), f'group{i//2}, item{i}', 'fixture',
                              (Decimal(i),) * 4) for i in range(450)}
        groups = comparisons(foods)
        seen = set()
        for key, count in [('train', 180), ('validation', 12), ('test', 12)]:
            rows = groups[key]
            self.assertEqual(len(rows), count)
            self.assertEqual(len(set(row['lang'] for row in rows)), 3)
            families = {row['family'] for row in rows}
            self.assertFalse(families & seen)
            seen.update(families)
            for row in rows:
                winner = row['sources']['AB'.index(row['choice'])]
                self.assertIn(foods[winner].title, row['answer'])
                self.assertIn(row['quantity'], row['answer'])
                self.assertIn(row['quantity'], row['messages'][0]['content'])
