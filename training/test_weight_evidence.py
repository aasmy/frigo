import unittest

from dialogues import conversation
from weight_evidence import resolve


class WeightEvidenceTests(unittest.TestCase):
    def find(self, stock, log, question):
        return resolve(conversation(question, stock, [log, 'Apple 999 g'])).amount

    def test_no_digits_from_other_item_or_acknowledgement(self):
        self.assertIsNone(self.find('Apple / fig', 'Fig = 241 g', 'How many grams of apple?'))
        self.assertEqual(self.find('Apple / fig', 'Apple = 11 g, fig = 2 g', 'Weight of fig?'), '2')

    def test_update_after_uninformative_greeting(self):
        self.assertEqual(self.find('Here is a note.', 'I have 81 g of barley and 22 g of rice.',
                                   'How many grams of rice?'), '22')
        self.assertIsNone(self.find('Here is a note.', 'I have 81 g of barley and no rice.',
                                    'How many grams of rice?'))

    def test_avoid_prefixes_of_compound_names(self):
        stock = 'barley, barley flour, barley flakes'
        self.assertIsNone(self.find(stock, '26 g of barley flour', 'Weight of barley?'))
        self.assertEqual(self.find(stock, '26 g of barley flour', 'Weight of barley flour?'), '26')

    def test_arabic_clitics_and_script_changes(self):
        self.assertEqual(self.find('تفاح وكمثرى', 'وزن كمثرى هو ٢٧ غ', 'وزن الكمثرى؟'), '27')
        self.assertIsNone(self.find('تمر وجوز', 'وزن تمر هو 42 غ', 'وزن الجوز؟'))

    def test_do_not_assign_quantity_from_an_adjacent_clause(self):
        self.assertIsNone(self.find('تفاح وكمثرى', 'تفاح ٧٠ غ وكمثرى بدون وزن', 'وزن الكمثرى؟'))
        self.assertIsNone(self.find('عندي ملاحظة', 'عديت ٥ ورقات نعنع ووزنت ٣٢ غ رز',
                                    'كم غرام نعنع وزنت؟'))

    def test_prefer_explicit_replacement_direction(self):
        self.assertEqual(self.find('corn / rye', 'Corn 24 g to 37 g', 'Weight of corn?'), '37')
        self.assertEqual(self.find('corn / rye', 'Corn 24 g instead of 37 g', 'Weight of corn?'), '24')
        self.assertEqual(self.find('corn / rye', 'Corn was 24 g but actually 37 g', 'Weight of corn?'), '37')
        self.assertEqual(self.find('تفاح / موز', 'موز ٢٤ غ بدل 37 غ', 'وزن موز؟'), '24')

    def test_no_guess_on_conflicts_or_partial_units(self):
        for note in ('corn 12 g or 37 g', 'corn 23 kg', 'corn -2 g', 'corn 1.5 g',
                     '1.5 g of corn', 'corn 12 g. Corn 6 g', 'corn 0 g', '13 g of corn, corrected to 24 g'):
            self.assertIsNone(self.find('corn / rice', note, 'Weight of corn?'), note)

    def test_do_not_guess_between_subjects(self):
        self.assertIsNone(self.find('rolled oats / bran', 'Rolled oats 72 g', 'Weights of rolled oats and bran?'))
        self.assertIsNone(self.find('oats / bran', 'Oats 72 g', 'How much oats and bran?'))
