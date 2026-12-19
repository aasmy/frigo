import unittest

from list_checks import LICENSE, cases, pair


class ListTests(unittest.TestCase):
    recipe = dict(name='خضار', revision=4, license=LICENSE,
                  items=['2 بصل', 'نعنع (اختياري)', 'خيار'])
    translation = '4|Vegetables|2 onions|mint (optional)|cucumber'

    def test_prompt_does_not_identify_the_removed_line(self):
        uid, languages = next(pair([self.recipe], [self.translation]))
        rows = list(cases(uid, languages))
        for lang in ('en', 'ar'):
            group = [r for r in rows if r['lang'] == lang]
            self.assertEqual([r['missing'] for r in group], [0, 1, 2, None])
            for row in group:
                messages = row['messages']
                self.assertEqual(messages[0], group[0]['messages'][0])
                self.assertEqual(messages[2:], group[0]['messages'][2:])
                listed = set(messages[0]['content'].splitlines()[2:])
                stock = set(messages[1]['content'].splitlines()[1:])
                self.assertFalse(stock - listed)
                expected = set() if row['missing'] is None else {'- '+row['answer']}
                self.assertEqual(listed - stock, expected)

    def test_changes_to_optional_items_amounts_or_revision_fail(self):
        text = self.translation
        for lines in [[text.replace('2 onions', '3 onions')], [text.replace('(optional)', '')],
                      [text.replace('4|', '9|')], [text, text], [text.rsplit('|', 1)[0]]]:
            with self.assertRaises(ValueError):
                list(pair([self.recipe], lines))

    def test_duplicate_line_is_ambiguous(self):
        with self.assertRaisesRegex(ValueError, 'Ambiguous'):
            list(cases(7, {'ar': ('وصفة', ['زيت', 'ملح', 'زيْت'])}))
