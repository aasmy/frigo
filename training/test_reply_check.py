from collections import Counter
from copy import deepcopy
import unittest

from market_course import generate, phrases, vocabulary
from reply_course import lessons, readers, templates
from reply_check import evidence, inspect, sample, screen
from test_answer_spans import vocabulary as tokenizer


class ReplyCheckTests(unittest.TestCase):
    def setUp(self):
        self.base = list(generate('train', vocabulary()['train'], phrases(), 4))
        self.rows = list(lessons(self.base, 'train'))
        self.parsers = readers('train')

    def reject(self, row):
        with self.assertRaises(ValueError):
            evidence(row, self.base[row['evidence']], self.parsers[int(row['lang'] == 'ar')],
                     templates(), 'train')

    def test_amount_or_wrong_inventory_item_is_rejected(self):
        row = deepcopy(next(r for r in self.rows if r['missing']))
        row['answer'] += ' 256 g'
        self.reject(row)
        other = deepcopy(self.rows[0])
        other['answer'] = self.rows[1]['answer']
        self.reject(other)

    def test_assistant_and_user_utterances_checked(self):
        row = next(r for r in self.rows if r['topic'] == 'resolve')
        for idx in (-1, -2, -3):
            damaged = deepcopy(row)
            damaged['messages'][idx]['content'] = 'wrong'
            self.reject(damaged)

    def test_protected_utterances_cannot_enter_practice(self):
        locked = set()
        result = inspect(self.rows, self.base, 'train', tokenizer(), locked)
        self.assertEqual(result['rows'], 80)
        with self.assertRaisesRegex(ValueError, 'Protected'):
            inspect(self.rows, self.base, 'train', tokenizer(), locked)

    def test_ordinary_words_cannot_hide_another_sensitive_term(self):
        self.assertEqual(screen('red kidney beans', 0), ('beans',))
        self.assertEqual(screen('احذف شغلتين، حليب وزيت', 2), ('two_items',))
        for text, lang in [('red kidney beans with an allergy', 0), ('kidney disease', 0),
                           ('احذف شغلتين، حساسية من الحليب', 2)]:
            with self.assertRaises(ValueError):
                screen(text, lang)

    def test_preserve_complete_balanced_kitchens(self):
        for split in ('test', 'development'):
            kept = sample(split, 120)
            self.assertEqual(kept, sample(split, 120))
            self.assertEqual(len(set(kept)), 8)
            self.assertEqual(Counter(i % 4 for i in kept), dict.fromkeys(range(4), 2))
