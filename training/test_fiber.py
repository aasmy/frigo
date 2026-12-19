import unittest

from fiber import dietary_fiber


class FiberTests(unittest.TestCase):
    def setUp(self):
        self.definition = [dict(id='1079', name='Fiber, total dietary', unit_name='G')]
        self.zero = dict(fdc_id='1', nutrient_id='1079', amount='0')

    def test_exact_id_and_missing_distinct_from_reported_zero(self):
        values = dietary_fiber({'1', '2'}, self.definition, [
            self.zero, dict(self.zero, fdc_id='2', nutrient_id='1003'),
            dict(self.zero, fdc_id='3', amount='23')])
        self.assertEqual(values, {'1': 0.0})

    def test_unknown_units_duplicates_and_invalid_values(self):
        with self.assertRaises(ValueError):
            dietary_fiber({'1'}, [dict(self.definition[0], unit_name='MG')], [self.zero])
        with self.assertRaises(ValueError):
            dietary_fiber({'1'}, self.definition, [self.zero, self.zero])
        for amount in ('NaN', '-0.1', '100.1', '0.001'):
            with self.assertRaises(ValueError):
                dietary_fiber({'1'}, self.definition, [dict(self.zero, amount=amount)])
