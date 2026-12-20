import json
import unittest

from routing.potassium import DATA, potassium_mg


class PotassiumTest(unittest.TestCase):
    definition = {"id": "1092", "name": "Potassium, K", "unit_name": "MG"}
    row = {"fdc_id": "168462", "nutrient_id": "1092", "amount": "558.0"}

    def test_only_matching_food_and_nutrient(self):
        rows = [self.row, dict(self.row, nutrient_id="1093"),
                dict(self.row, fdc_id="171688")]
        self.assertEqual(potassium_mg({"168462"}, [self.definition], rows), {"168462": 558})

    def test_rejects_missing_repeated_or_incorrect_units(self):
        for definitions in ([], [self.definition] * 2, [dict(self.definition, unit_name="G")]):
            with self.assertRaises(ValueError):
                potassium_mg({"168462"}, definitions, [self.row])
        for rows in ([], [self.row] * 2, [dict(self.row, nutrient_id="1093")]):
            with self.assertRaises(ValueError):
                potassium_mg({"168462"}, [self.definition], rows)

    def test_no_rounding_or_silent_fill(self):
        for bad in (None, "", "unknown", "NaN", "Infinity", "-1", "0.5", "100001"):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                potassium_mg({"168462"}, [self.definition], [dict(self.row, amount=bad)])

    def test_bundled_ids(self):
        tables = [json.loads((DATA / f"{name}.json").read_text(encoding="utf-8"))
                  for name in ("nutrition", "potassium")]
        foods, values = tables
        self.assertEqual({str(row[0]) for row in foods.values()}, set(values))
        self.assertEqual(values[str(foods["spinach"][0])], 558)
        self.assertEqual(values[str(foods["banana"][0])], 358)
