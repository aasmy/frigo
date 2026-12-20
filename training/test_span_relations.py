import unittest

from answer_spans import boundaries, options
from dialogues import conversation
from span_relations import COLUMNS, relations
from test_answer_spans import vocabulary


def features(question, stock, edits):
    ids, words = boundaries(conversation(question, stock, edits), vocabulary())
    spans = list(options(words))
    return [(text, dict(zip(COLUMNS, values, strict=True)))
            for (_, _, text), values in zip(spans, relations(ids, words, spans), strict=True)]


class LinkTests(unittest.TestCase):
    def test_links_compound_to_its_own_amount(self):
        rows = features('How much green tea?', 'black tea / green tea',
                        ['Black tea = 18 g\ngreen tea = 73 g', 'Noted.'])
        by_name = dict(rows)
        self.assertTrue(by_name['73']['left_context_in_question'])
        self.assertFalse(by_name['18']['left_context_in_question'])
        self.assertTrue(by_name['green tea']['whole_context'])
        self.assertFalse(by_name['tea']['whole_context'])
        self.assertTrue(by_name['18']['shared_context'])

    def test_absent_weight_and_assistant_text(self):
        rows = features('وزن تفاح؟', 'تفاح / جوز', ['جوز = ١٩٫٥ غ', 'تفاح = ٤ غ'])
        self.assertFalse(any(r['shared_context'] for _, r in rows))
        self.assertTrue(dict(rows)['١٩٫٥']['number'])
        self.assertNotIn('٤', dict(rows))

    def test_repeated_text_and_turn_order(self):
        rows = features('Which?', 'rice / peas', ['Buy rice', 'Peas', 'Buy peas', 'Rice'])
        a, b = [r for text, r in rows if text == 'rice']
        self.assertTrue(a['from_context'] and b['from_earlier'])
        self.assertTrue(a['occurs_earlier'] and not b['occurs_update'])
        self.assertTrue(dict(rows)['peas']['from_update'])

    def test_rejects_bad_boundaries_and_injected_candidates(self):
        ids, words = boundaries(conversation('Choose?', 'Oats'), vocabulary())
        spans = list(options(words))
        for tokens, candidates in [(ids[:-1], spans), (ids, spans[::-1]), (ids, [(0, 0, '25')])]:
            with self.assertRaises(ValueError):
                relations(tokens, words, candidates)

    def test_no_cross_message_neighbors(self):
        rows = features('Beans?', 'Beans', ['12 g', 'OK', 'Beans', 'OK', '99 g', 'OK'])
        for n in ('12', '99'):
            self.assertFalse(dict(rows)[n]['left_in_question'])

    def test_diacritics_and_reversed_order(self):
        rows = features('كم وزن الرّز؟', 'الرز / العدس', ['٢٠ الرز، ٨٠ العدس', 'تم'])
        self.assertTrue(dict(rows)['٢٠']['right_context_in_question'])
        self.assertFalse(dict(rows)['٨٠']['right_context_in_question'])
