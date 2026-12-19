import unittest

try:
    import pyarrow
except ImportError:
    pyarrow = None


@unittest.skipIf(pyarrow is None, 'Requires the local data environment')
class PairedRequestTests(unittest.TestCase):
    def test_keep_identical_labels_only(self):
        from paired_requests import pair
        en = {'1': ('cooking_recipe', 'Show a recipe')}
        ar = {'1': ('cooking_recipe', 'فرجيني وصفة')}
        row, = pair(en, ar)
        self.assertEqual(set(row), {'id', 'intent', 'en', 'ar'})
        with self.assertRaises(ValueError):
            list(pair(en, {}))
        with self.assertRaises(ValueError):
            list(pair(en, {'1': ('takeaway_order', 'بدي اطلب')}))

    def test_either_language_reserves_the_pair(self):
        from paired_requests import select
        held = dict(id='1', intent='cooking_recipe', en='How do I cook rice?', ar='كيف أطبخ الرز؟')
        rows, counts = select(dict(test=[held], validation=[],
            train=[dict(held, id='2', en='Show a recipe for rice', ar='كيف اطبخ الرز'),
                   dict(held, id='3', ar='سؤال مختلف', en='HOW do I cook rice')]))
        self.assertEqual(rows['test'], [held])
        self.assertFalse(rows['train'])
        self.assertEqual(counts['train-duplicate'], 2)
        with self.assertRaises(ValueError):
            select(dict(test=[held], validation=[], train=[held]))

    def test_screen_both_languages_and_drop_the_whole_pair(self):
        from paired_requests import select
        for language, value in [('en', 'The order number is 55512345555'),
                                ('ar', 'رقم هاتف الضيف هو ٥٥٥٥٥٥٥'),
                                ('en', 'Use https://example.org here'),
                                ('ar', 'عندي حساسية قوية من الجوز')]:
            row = dict(id='1', intent='cooking_recipe', en='Make a salad', ar='اعمل سلطة')
            row[language] = value
            rows, counts = select(dict(test=[], validation=[], train=[row]))
            self.assertEqual(counts, {'train-filtered': 1})
            self.assertFalse(rows['train'])
