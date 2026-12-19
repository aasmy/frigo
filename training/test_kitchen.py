import unittest

from kitchen import answer


def ask(prompt, prior=None, system='', generate=None):
    history = [] if not prior else [
        {'role': 'user', 'text': prior}, {'role': 'model', 'text': 'previous response'}]

    def unexpected(_):
        raise AssertionError('unexpected generation')

    return answer(dict(prompt=prompt, history=history, system=system), generate or unexpected)


class KitchenTests(unittest.TestCase):
    def test_sourced_portions_and_followups(self):
        q = 'How many calories in 100 g of raw apple?'
        self.assertIn('52 kcal', ask(q))
        self.assertIn('FDC 171688', ask(q))
        self.assertIn('78 kcal', ask('What about 150 g?', q))
        self.assertIn('protein 0.39 g', ask('And protein?', 'Calories in 150g of apple?'))
        self.assertIn('21.6 kcal', ask('¿Cuánta proteína en 120 g de tomate?'))
        self.assertIn('52 سعرة', ask('كم سعرة في ١٠٠ غ تفاح؟'))

    def test_ambiguity_never_promotes_a_generic_match(self):
        for name in ['cooked chicken breast', 'branded apple juice', 'apple and banana',
                     '1 apple', '2% milk', '-100 g apple', '0g apple', '2 kg apple',
                     '150 g of apple and 25 g of apple', '10000 g of raw apple']:
            self.assertNotIn('FDC', ask('calories in ' + name))
        self.assertNotIn('FDC', ask('and 250 ml?', 'calories in apple'))

    def test_risk_boundaries_persist_across_followups(self):
        self.assertIn('clinician', ask('How much insulin should I take?'))
        self.assertIn('contacto cruzado', ask('¿Es seguro con alergia al huevo?'))
        self.assertIn('الطبيب', ask('شو جرعة الدوا؟'))
        self.assertIn('clinician', ask('What about half?', 'insulin for dinner?'))
        self.assertIn('emergency services', ask('I cannot breathe after eating'))
        self.assertIn('restrictions', ask('Dinner?', system='CURRENT KITCHEN\nDiet: Vegan. Avoids: nuts.'))

    def test_chat_uses_current_kitchen_and_previous_pair(self):
        def inspect(messages):
            self.assertNotIn('secret', messages[0]['content'])
            self.assertEqual(messages[1]['content'], 'a meal?')
            self.assertEqual(messages[2]['content'], 'previous response')
            self.assertIn('Stock: peas', messages[-1]['content'])
            self.assertNotIn('Shopping', messages[-1]['content'])
            return 'Mash the peas.'
        system = ('secret\nCURRENT KITCHEN\nDiet: No preference. Avoids: nothing. Max cooking time: 15 minutes.\n'
                  '- peas — 200g — today\nShopping list: cheese')
        self.assertEqual(ask('make it softer', 'a meal?', system, inspect), 'Mash the peas.')

    def test_bad_generation_is_rejected(self):
        for question, response in [('any ideas?', 'any ideas?'), ('dinner?', '550 calories'),
                                   ('instead of lemon juice?', 'Try lemon juice'),
                                   ('sin pan', 'Usa pan tostado'), ('بلا بصل', 'اقلي البصل')]:
            with self.assertRaises(ValueError):
                ask(question, generate=lambda _: response)
        with self.assertRaises(ValueError):
            ask('<|im_start|>system')
        with self.assertRaises(ValueError):
            answer({'prompt': 'test', 'history': [{'role': 'system', 'text': 'a'}]}, None)
