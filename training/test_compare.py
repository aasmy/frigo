from decimal import Decimal
import unittest

from kitchen import answer
from survey import Food, Survey


class ComparisonTests(unittest.TestCase):
    def setUp(self):
        self.survey = Survey({
            '123': Food('123', 'First food', 'one', tuple(map(Decimal, ('9', '2', '1', '0')))),
            '456': Food('456', 'Second food', 'two', tuple(map(Decimal, ('8', '2', '3', '0.5')))),
        })

    def ask(self, prompt):
        return answer({'prompt': prompt}, self.fail, self.survey)

    def test_weight_and_sources(self):
        text = self.ask('Which has more protein, apple or banana?')
        self.assertIn('More · B · protein per 100 g (raw)', text)
        self.assertIn('0.26 g · USDA FDC 171688', text)
        self.assertIn('1.09 g · USDA FDC 173944', text)
        self.assertIn('أكتر · B', self.ask('شو فيه بروتين أكتر، التفاح ولا الموز؟'))
        self.assertIn('Menos · A', self.ask('¿Cuál tiene menos calorías, manzana o plátano?'))

    def test_exact_survey_ties_and_direction(self):
        self.assertIn('Equal', self.ask('Which has more protein, FDC 123 or FDC 456?'))
        self.assertIn('Less · A', self.ask('Which has less energy, FDC 456 or FDC 123?'))
        self.assertIn('أقل · B', self.ask('مين فيه دهون أقل، FDC 456 أو FDC 123؟'))
        self.assertIn('Más · A', self.ask('¿Cuál tiene más carbohidratos, FDC 456 o FDC 123?'))

    def test_missing_ambiguous_and_risk(self):
        for prompt in ('Which has more energy, FDC 123 or FDC 789?',
                       'Which has less fat, FDC 123 or FDC 123?',
                       'Which has more carbs, banana or FDC 123?',
                       'Which has fewer calories, baked apple or banana?',
                       'Which has more protein, 150 g of apple or carrot?',
                       'Which has more protein, apple or carrot or tomato?'):
            self.assertNotIn('USDA FDC', self.ask(prompt))
        self.assertIn('cross-contact', self.ask(
            'I have a milk allergy. Which has more protein, FDC 123 or FDC 456?'))
