import unittest

from sodium import sodium_mg


class SodiumTests(unittest.TestCase):
    definition = dict(id='1093', name='Sodium, Na', unit_name='MG')
    zero = dict(fdc_id='1', nutrient_id='1093', amount='0')

    def test_only_exact_ids_and_milligrams(self):
        rows = [self.zero, dict(self.zero, fdc_id='2', amount='79.0'),
                dict(self.zero, nutrient_id='1003'), dict(self.zero, fdc_id='3')]
        self.assertEqual(sodium_mg({'1', '2'}, [self.definition], rows), {'1': 0, '2': 79})

    def test_bad_unit_duplicate_or_missing_must_block_refresh(self):
        for definitions, rows in [
            ([dict(self.definition, unit_name='G')], [self.zero]),
            ([dict(self.definition, name='Salt')], [self.zero]),
            ([self.definition], [self.zero, self.zero]),
            ([self.definition], [dict(self.zero, fdc_id='2')]),
        ]:
            with self.assertRaises(ValueError):
                sodium_mg({'1'}, definitions, rows)
        for value in ('', 'NaN', '-1', '100001', '0.1'):
            with self.assertRaises(ValueError):
                sodium_mg({'1'}, [self.definition], [dict(self.zero, amount=value)])
