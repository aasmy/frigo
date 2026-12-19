import unittest
from decimal import Decimal
from pathlib import Path
from tempfile import TemporaryDirectory

from kitchen import answer
from survey import Food, Survey, read_survey


class SurveyTests(unittest.TestCase):
    def setUp(self):
        self.db = Survey({'2705385': Food('2705385', 'Milk, whole', '1002',
                                          tuple(map(Decimal, ('61', '3.27', '4.63', '3.2'))))})

    def ask(self, text, history=()):
        return answer({'prompt': text, 'history': list(history)}, self.fail, self.db)

    def test_source_and_portion_persist_without_generated_math(self):
        question = 'Calories in 200 g of Milk, whole?'
        result = self.ask(question)
        self.assertIn('122 kcal', result)
        self.assertIn('protein 6.54 g', result)
        self.assertIn('FDC 2705385', result)
        history = [{'role': 'user', 'text': question}, {'role': 'model', 'text': result}]
        self.assertIn('30.5 kcal', self.ask('And 50 g?', history))
        self.assertIn('61 kcal', self.ask('FDC 2705385'))
        self.assertIn('30.5 سعرة', self.ask('كم سعرة في 50 غ من FDC 2705385؟'))
        self.assertIn('proteína 3.27', self.ask('¿Cuánta proteína en 100 g de FDC 2705385?'))

    def test_no_partial_names_or_unverified_sources(self):
        for text in ('calories in milk', 'calories in raw Milk, whole', 'FDC 2705385 and rice',
                     'calories in cooked apple', 'FDC 27053850', 'FDC 2705385 5kg'):
            self.assertNotIn('USDA FDC', self.ask(text))
        with self.assertRaises(ValueError):
            Survey({'1': self.db.foods['2705385'], '2': self.db.foods['2705385']})
        with TemporaryDirectory() as folder:
            source = Path(folder) / 'source.zip'
            source.write_bytes(b'bad')
            with self.assertRaisesRegex(ValueError, 'checksum'):
                read_survey(source)
