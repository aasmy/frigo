import unittest

from dialogues import example
from repetition import inspect, loop, summarize, words


class RepetitionTests(unittest.TestCase):
    def test_catches_short_loops_and_numbers(self):
        for text in ['stir now, stir now... STIR now', '1.5–1.5–1.5',
                     'قلّب معه شوي وقلب معه شوي وقلب معه شوي وقلب معه شوي',
                     'ضع الملح. ' * 3, 'mix ' * 6, '١٫٥ - ١٫٥ - ١٫٥']:
            self.assertTrue(loop(words(text)), text)

    def test_different_ingredients_are_not_a_loop(self):
        for text in ['stir now, stir now', '1 cup sugar, 1 cup milk, 1 cup flour',
                     'ملعقة زيت، ملعقة ملح، ملعقة كمون', 'No, no, no.', '']:
            self.assertFalse(loop(words(text)), text)

    def test_completion_and_echo_are_separate_flags(self):
        row = example('en', 'meal', 'What next?', 'Serve.', history=('Rice?', 'Boil it.'))
        reply = dict(lang='en', topic='meal', reply='boil it!', ended=True)
        self.assertEqual(inspect(row, reply), ['earlier_reply'])
        self.assertEqual(inspect(row, dict(reply, reply='WHAT NEXT')), ['prompt_echo'])
        result = summarize([row], [dict(reply, ended=False, reply='stir it ' * 3)])
        self.assertEqual(result['flagged'], 1)
        self.assertEqual(result['counts'], {'loop': 1, 'incomplete': 1})
        with self.assertRaises(ValueError):
            summarize([row], [])
