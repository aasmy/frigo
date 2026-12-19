from collections import Counter
import unittest

from dialogues import example
from history_course import extend, scenarios, TEXT


class HistoryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.lines = TEXT.read_text('utf-8-sig').splitlines()[1:]
        cls.base = {s: [] for s in ('train', 'validation', 'test', 'blind')}

    def test_only_opening_changes(self):
        result = extend(self.base, self.lines)
        self.assertEqual([len(result[k]) for k in self.base], [192, 24, 60, 0])
        for split, group in result.items():
            self.assertEqual(Counter(r['lang'] for r in group)['ar'], len(group)//2)
            for i in range(0, len(group), 6):
                a, b = group[i+2], group[i+5]
                self.assertEqual(len(a['messages']), 6)
                self.assertNotEqual(a['messages'][1], b['messages'][1])
                self.assertEqual(a['messages'][2:], b['messages'][2:])
                self.assertEqual(a['other'], b['selected'])
                self.assertNotEqual(a['answer'], b['answer'])
        self.assertTrue(all(not v for v in self.base.values()))

    def test_translation_partition_and_preference_are_checked(self):
        en, ar = self.lines[:2]
        for lines in [[en], [en, ar, ar], [en, ar.replace('test|', 'train|')],
                      [en.replace('How do I start?', 'Add rosemary now?'), ar],
                      [en.replace('Stir finely chopped rosemary', 'Stir finely chopped sage'), ar]]:
            with self.assertRaises(ValueError):
                list(scenarios(lines))

    def test_existing_prompt_or_target_cannot_enter_evaluation(self):
        cases = list(scenarios(self.lines[:2]))
        answer = cases[0][1]['answer']
        question = cases[2][1]['messages'][-1]['content']
        for q, a in [(question, 'New'), ('New', answer)]:
            with self.assertRaises(ValueError):
                extend(dict(self.base, train=[example('en', 'meal', q, a)]), self.lines)
