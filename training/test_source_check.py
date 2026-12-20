from decimal import Decimal
import unittest

from dialogues import SYSTEM
from source_check import authorize


class SourceChecks(unittest.TestCase):
    def setUp(self):
        self.names = {123456: ('Fruit', '9'), 123457: ('Bread', '18')}
        self.facts = {(123456, '1003'): Decimal('0'), (123457, '1003'): Decimal('2.3')}
        self.text = SYSTEM+'\nUSDA per 100 g\nA | Fruit | FDC 123456 | protein 0 g | fat 1 g'
        self.text += '\nB | Bread | FDC 123457 | protein 2.3 g | fat 0 g'
        self.question = 'How much protein for A?'

    def answer(self, index, question=None, text=None):
        messages = [dict(role='system', content=text or self.text),
                    dict(role='user', content=question or self.question)]
        return authorize(messages, index, self.names, self.facts)

    def test_only_selected_source_and_field_are_allowed(self):
        self.assertEqual(self.answer(0), '0 g FDC 123456')
        self.assertEqual(self.answer(2, 'How much protein for B?'), '2.3 g FDC 123457')
        for slot in (-1, 1, 2, 3, 4, True, None):
            self.assertIsNone(self.answer(slot))

    def test_unverified_reference_or_measurement_is_rejected(self):
        for before, after in [('0 g |', '0.1 g |'), ('0 g |', '0 kg |'),
                              ('Fruit', 'Juice'), ('123456', '123458'),
                              ('per 100 g', 'per serving'), ('protein 0 g', 'fat 0 g')]:
            self.assertIsNone(self.answer(0, text=self.text.replace(before, after)))
        self.assertIsNone(self.answer(1, 'How much fat for A?'))

    def test_conflicting_or_missing_requested_fields_fail_closed(self):
        for prompt in ('How much protein for A or B?', 'How much protein for A? Actually B.',
                       'How much salt for A?', 'How much protein?', 'How much protein for 150 g of A?'):
            self.assertIsNone(self.answer(0, prompt))
        self.assertIsNone(self.answer(0, text=self.text.replace('protein 0 g', 'dietary fiber 0 g')))

    def test_arabic_source_and_zero(self):
        text = self.text.replace('per 100 g', 'لكل 100 غ').replace('A |', 'أ |').replace('B |', 'ب |')
        body = text[len(SYSTEM):].replace('protein', 'بروتين').replace('fat', 'دهون').replace(' g', ' غ')
        self.assertEqual(self.answer(0, 'كم بروتين في أ؟', SYSTEM+body), '0 غ FDC 123456')
