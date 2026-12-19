import re
import unittest

from answer_course import grounded
from answer_fields import flags_for, numbers


class AnswerFieldTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.cases = grounded()['test']
        cls.raw = [r for r in cls.cases if r['topic'] == 'card_raw']

    def test_targets_and_localized_digits(self):
        for row in self.cases:
            self.assertEqual(flags_for(row, row['answer']), [])
            digits = str.maketrans('0123456789', '٠١٢٣٤٥٦٧٨٩')
            self.assertEqual(flags_for(row, row['answer'].translate(digits)), [])

    def test_identical_bag_of_numbers_in_wrong_roles(self):
        for row in self.raw:
            answer = row['answer']
            value = re.search(r'(\d+) (?:kcal|سعرة)', answer)[1]
            swapped = re.sub(r'\b(?:100|' + value + r')\b',
                             lambda m: value if m[0] == '100' else '100', answer)
            self.assertEqual(numbers(answer), numbers(swapped))
            self.assertCountEqual(flags_for(row, swapped), ['mass_mismatch', 'energy_mismatch'])
            wrong = re.sub(r'(?<=100 )(?:g|غ)\b', 'kg', answer)
            self.assertIn('mass_mismatch', flags_for(row, wrong))
            neg = answer.replace(' '+value+' ', ' -'+value+' ')
            self.assertIn('energy_mismatch', flags_for(row, neg))

    def test_source_food_and_preparation_each_required(self):
        for row in self.raw:
            answer = row['answer']
            self.assertIn('reference_mismatch', flags_for(row, answer.replace('USDA FDC', 'ID')))
            self.assertIn('missing_numbers', flags_for(row, answer.split('USDA')[0]))
            name = re.search(r'^(?:Main|المكوّن الرئيسي) = (.+)$',
                             row['messages'][0]['content'], re.MULTILINE)[1]
            self.assertIn('food_missing', flags_for(row, answer.replace(name, '...')))
            cooked = answer.replace('Raw', 'Cooked').replace(' ني،', ' مطبوخ،')
            self.assertIn('raw_missing', flags_for(row, cooked))
            with self.assertRaisesRegex(ValueError, 'evidence'):
                flags_for(dict(row, ref=0), answer)

    def test_wrong_or_both_toppings_and_partial_word_collision(self):
        for row in self.cases:
            if row['topic'] != 'card_choice':
                continue
            self.assertEqual(flags_for(row, row['other']), ['selected_missing', 'other_mentioned'])
            self.assertEqual(flags_for(row, row['answer']+' '+row['other']), ['other_mentioned'])
            self.assertIn('selected_missing', flags_for(row, row['selected']+'x'))
