import unittest

from answer_lengths import profile


class AnswerLengths(unittest.TestCase):
    def test_token_budget_and_row_frequency_are_distinct(self):
        rows = [dict(lang='ar', topic='weight', answer=answer) for answer in ('١٢', '12345', 'longer')]
        result = profile(rows, lambda text: [7]*len(text))
        self.assertEqual(result['ar-weight'], result['ar'])
        self.assertEqual(result['ar'], dict(rows=3, tokens=13, median=5, short=2,
                         short_tokens=7, digits=2, starts=1, most_common=[(7, 3)]))

    def test_keeps_topics_and_languages_separate(self):
        rows = [dict(lang=lang, topic=topic, answer='abc')
                for lang in ['ar', 'en'] for topic in ['one', 'two']]
        result = profile(rows, lambda text: [6])
        self.assertEqual(result['ar']['rows'], 2)
        self.assertEqual(result['en-one']['rows'], 1)

    def test_invalid_or_empty_examples_fail(self):
        row = dict(lang='ar', topic='stock', answer='x')
        for rows in ([], [row], [dict(row, answer='')], [dict(row, lang='other')]):
            with self.assertRaises(ValueError):
                profile(rows, lambda text: [1] if text else [])
