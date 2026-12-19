from decimal import Decimal
import random
import unittest

from measurement_audit import recover
from measurement_cards import make_pair


class MeasurementAudit(unittest.TestCase):
    def setUp(self):
        self.names = {173456: ('One', '11'), 173457: ('Two', '11')}
        self.facts = {(key, nutrient): Decimal(value) for key in self.names
                      for nutrient, value in zip(('1003', '1004', '1005', '1079'), ('0', '2.1', '8', '1'))}
        a, b = [dict(id=key, title=name, values={k: str(v) for (n, k), v in self.facts.items() if n == key})
                for key, (name, _) in self.names.items()]
        self.rows = list(make_pair(a, b, '1003', 0, 1, random.Random(9)))

    def test_reads_zero_and_missing_independently_of_private_metadata(self):
        for row in self.rows:
            result, _ = recover(row['messages'], self.names, self.facts)
            self.assertEqual(result, {k: row[k] for k in result})
            if not result['hidden']:
                self.assertTrue(result['answer'].startswith('0 '))

    def test_duplicate_source_or_bad_quantity_is_rejected(self):
        for before, after in [('FDC 173457', 'FDC 173456'), ('One |', 'Two |'),
                              ('protein 0 g', 'protein 5 g'), ('protein 0 g', 'protein 0 kg'),
                              ('USDA per 100 g', 'USDA per 10 g')]:
            context, user = self.rows[0]['messages']
            altered = dict(context, content=context['content'].replace(before, after))
            with self.assertRaises(ValueError):
                recover([altered, user], self.names, self.facts)

    def test_ambiguous_row_is_rejected(self):
        context, user = self.rows[0]['messages']
        with self.assertRaises(ValueError):
            recover([context, dict(user, content=user['content']+' B')], self.names, self.facts)
