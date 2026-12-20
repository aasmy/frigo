from decimal import Decimal
from unittest import TestCase
from unittest.mock import patch

from dialogues import SYSTEM
from field_selector import parse
from request_review import check


class RequestReviewTests(TestCase):
    def setUp(self):
        facts = SYSTEM+'\nUSDA per 100 g\nA | Apple | FDC 123456 | protein 1 g | fat 0 g'
        facts += '\nB | Other | FDC 123457 | fat 0 g | protein 1 g'
        self.messages = [dict(role='system', content=facts), dict(role='user', content='test')]
        self.names = {123456: ('Apple', '9'), 123457: ('Other', '9')}

    def compare(self, amount):
        cases = [dict(index=0, group='visible', target=0, question=q, answer='1 g FDC 123456')
                 for q in ['How much protein for A?', 'Read protein in A', 'How much protein for A?']]
        cases.append(dict(index=0, group='absent', target=4, question='How much protein?',
                          answer='unavailable'))
        with patch('request_review.infer', return_value=[0, 0, 3, 0]):
            return check([{'messages': self.messages}], [parse(self.messages)], cases,
                         None, None, self.names, {(123456, '1003'): Decimal(amount)})

    def test_missing_and_wrong_row_are_distinct_from_missed_coverage(self):
        result = self.compare('1')
        raw = result['raw']['counts']['all']
        self.assertEqual((raw['wrong_when_missing'], raw['wrong_slot'], raw['right_value']), (1, 1, 2))
        checked = result['checked']
        self.assertEqual(checked['choices'], [0, 4, 4, 4])
        self.assertEqual(checked['counts']['all']['missed'], 2)

    def test_reject_even_the_right_slot_when_source_disagrees(self):
        self.assertEqual(self.compare('2')['checked']['counts']['all']['shown'], 0)
