import unittest

from tokenizers import Tokenizer, models, pre_tokenizers

from answer_spans import boundaries, options, prepare
from dialogues import conversation


def vocabulary():
    tok = Tokenizer(models.WordLevel({'[UNK]': 5}, unk_token='[UNK]'))
    tok.pre_tokenizer = pre_tokenizers.Whitespace()
    return tok


class AnswerSpanTests(unittest.TestCase):
    def test_protect_role_and_list_boundaries(self):
        messages = conversation('Which one?', 'garlic / olive oil\nbeans', ['No beans.', 'Nothing'])
        ids, words = boundaries(messages, vocabulary())
        spans = [text for _, _, text in options(words)]
        self.assertIn('olive oil', spans)
        for name in ('Frigo', 'Nothing', 'garlic olive', 'oil beans', 'beans No'):
            self.assertNotIn(name, spans)
        self.assertTrue(all(ids[start] == ids[end] == 5 for _, start, end, _ in words))

    def test_diacritics_and_complete_numbers(self):
        messages = conversation('وزن؟ أو «مو مسجّل».', 'تفاح = 123 غ')
        _, words = boundaries(messages, vocabulary())
        names = [s[2] for s in options(words)]
        self.assertIn('مو مسجّل', names)
        self.assertIn('123', names)
        self.assertNotIn('23', names)

    def test_targets_do_not_change_prompt_or_options(self):
        row = dict(messages=conversation('apple', 'apple'), lang='en', topic='latest',
                   record=0, answer='apple', side=0)
        first, second = prepare([row, dict(row, answer='pear')], vocabulary())
        for k in ('ids', 'words', 'options'):
            self.assertEqual(first[k], second[k])
        self.assertEqual(len(first['matches']), 2)
        self.assertFalse(second['matches'])

    def test_preserve_compound_names_and_fractional_amounts(self):
        _, words = boundaries(conversation("za'atar mix = 12.5 g or ½ tbsp, ٩٫٢ or 1/3"), vocabulary())
        names = [s[2] for s in options(words)]
        for name in ("za'atar mix", '12.5', '٩٫٢', '1/3'):
            self.assertIn(name, names)
        for name in ('atar', '12', '5', '3', '٩'):
            self.assertNotIn(name, names)

    def test_reject_unexpected_instructions_and_roles(self):
        for role in ('assistant', 'system'):
            with self.assertRaises(ValueError):
                boundaries([dict(role=role, content='extra'), dict(role='user', content='food')],
                           vocabulary())
