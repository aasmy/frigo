from collections import Counter
from pathlib import Path
import unittest

from pantry_course import additions, cards, extend, FILE


class PantryCourseTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.pairs = list(cards(Path(__file__).with_name(FILE).read_text('utf-8-sig').splitlines()))
        cls.rows = list(additions(cls.pairs))

    def test_each_line_is_omitted_once_and_never_invented(self):
        self.assertEqual(len(self.pairs), 40)
        self.assertEqual(len(self.rows), 536)
        self.assertEqual(self.rows, list(additions(self.pairs)))
        controls = Counter()
        for row in self.rows:
            messages = row['messages']
            self.assertIn(len(messages), (4, 6))
            lines = lambda i: {x[2:] for x in messages[i]['content'].splitlines() if x.startswith('- ')}
            recipe, stock = lines(0), lines(1)
            self.assertFalse(stock - recipe)
            if row['missing'] is None:
                self.assertEqual(recipe, stock)
                self.assertIn(row['answer'], messages[-1]['content'])
                controls[row['lang']] += 1
            else:
                self.assertEqual(recipe-stock, {row['answer']})
        self.assertEqual(controls, {'ar': 40, 'en': 40})

    def test_rejects_missing_translations_and_repeated_items(self):
        for line in ('Soup|شوربة|a;b;c;d|زيت;ملح;جزر', 'Soup|شوربة|a;b;a;d|زيت;ملح;جزر;مي'):
            with self.assertRaises(ValueError):
                list(cards([line]))

    def test_reserved_or_duplicate_prompts_fail(self):
        self.assertEqual(extend([], self.rows, []), self.rows)
        with self.assertRaises(ValueError):
            extend([], self.rows, self.rows[:1])
        with self.assertRaises(ValueError):
            extend(self.rows[:1], self.rows, [])
