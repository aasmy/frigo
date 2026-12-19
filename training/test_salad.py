from itertools import product
import unittest

from kitchen import answer
from rollout import CASES
from salad import GROUPS, simple_salad


class SaladTests(unittest.TestCase):
    def test_actual_first_answer_and_corrected_followup(self):
        for lang, stock, first, follow, removed in CASES:
            if not stock:
                continue
            system = 'CURRENT KITCHEN\nDiet: No preference. Avoids: nothing. Max cooking time: Any.'
            for food in stock.replace('،', ',').split(','):
                system += '\n- ' + food.strip() + ' — 100 g — tomorrow'
            recipe = answer(dict(prompt=first, system=system), self.fail)
            self.assertIn(removed, recipe.lower())
            history = [dict(role='user', text=first), dict(role='model', text=recipe)]
            revised = answer(dict(prompt=follow, history=history, system=system), self.fail)
            self.assertNotIn(removed, revised.lower())
            self.assertIn(stock.replace('،', ',').split(',')[0], revised)

    def test_mix_all_supported_bases_without_chopping_them(self):
        for i, q in enumerate(('Cold salad?', '¿Una ensalada?', 'بدي سلطة')):
            for group in ('slice', 'dice', 'grate', 'herb'):
                for base, veg in product(GROUPS['base'][i].split('|'), GROUPS[group][i].split('|')):
                    reply = simple_salad([base, veg], [q], i)
                    self.assertIsNotNone(reply)
                    prep, mix = reply.split('. ', 1)
                    self.assertNotIn(base, prep)
                    self.assertIn(base, mix)
                    if group != 'grate':
                        self.assertIn(veg, prep)

    def test_unknown_food_or_complex_request_never_uses_the_shortcut(self):
        for items in (['dry beans', 'tomato'], ['raw chicken', 'mint'], ['lentils', 'mint'],
                      ['cooked lentils', 'tomato', 'unknown'], ['chicken', 'fennel']):
            self.assertIsNone(simple_salad(items, ['salad'], 0))
        for questions in (['salad without tomato'], ['cold salad', 'use a different dressing'],
                          ['I avoid mint', 'salad'], ['hot soup'], ['salad', 'without cooked lentils']):
            self.assertIsNone(simple_salad(['cooked lentils', 'mint', 'tomato'], questions, 0))

    def test_restrictions_are_checked_first(self):
        system = ('CURRENT KITCHEN\nDiet: Vegan. Avoids: mint. Max cooking time: Any.\n'
                  '- cooked lentils — 100 g — today\n- mint — 100 g — tomorrow')
        self.assertIn('restrictions', answer(dict(prompt='Cold salad?', system=system), self.fail))
        self.assertIn('allergy', answer(dict(prompt='Salad? I have an allergy.', system=system), self.fail))
