from collections import Counter, defaultdict
import unittest

from answer_course import assemble, grounded, last
from dialogues import example
from lessons import cards


class AnswerCourseTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rows = grounded()

    def test_no_shared_main_records_or_last_turns(self):
        ids, endings = set(), set()
        for split, total in [('train', 2304), ('validation', 84), ('test', 80)]:
            rows = self.rows[split]
            self.assertEqual(len(rows), total)
            self.assertEqual(Counter(r['lang'] for r in rows), {'ar': total//2, 'en': total//2})
            current = {r['ref'] for r in rows}
            questions = {last(r) for r in rows}
            self.assertTrue(ids.isdisjoint(current))
            self.assertTrue(endings.isdisjoint(questions))
            ids.update(current)
            endings.update(questions)
            for row in rows:
                self.assertEqual(row['messages'][-1]['role'], 'user')
                self.assertTrue(row['answer'])
                self.assertNotIn(row['answer'], [m['content'] for m in row['messages']])
                self.assertNotIn(row['topic'], str(row['messages']))

    def test_changes_in_history_require_different_answers(self):
        for rows in self.rows.values():
            twins = defaultdict(list)
            for row in rows:
                if row['topic'] == 'card_choice':
                    twins[row['ref'], row['lang'], row['pair']].append(row)
            self.assertTrue(twins)
            for a, b in twins.values():
                self.assertEqual(a['messages'][0], b['messages'][0])
                self.assertNotEqual(a['messages'][1], b['messages'][1])
                self.assertEqual(a['messages'][2:], b['messages'][2:])
                self.assertEqual(a['selected'], b['other'])
                self.assertEqual(b['selected'], a['other'])
                self.assertNotEqual(a['answer'], b['answer'])

    def test_exact_step_copy_and_raw_sources(self):
        lookup = {(c['fdc'], c['lang']): c for c in [*cards(), *cards('answer_cards.txt')]}
        for rows in self.rows.values():
            for row in rows:
                source = row['messages'][0]['content']
                card = lookup[row['ref'], row['lang']]
                self.assertIn(card['main'], source)
                self.assertIn(card['prep'], source)
                self.assertIn(card['serve'], source)
                self.assertIn(str(card['fdc']), source)
                if row['topic'] == 'card_raw':
                    self.assertIn(str(card['fdc']), row['answer'])
                    self.assertIn(f"{card['kcal']:g}", row['answer'])
                if row['topic'] in ('card_start', 'card_finish'):
                    self.assertIn(row['answer'], source)

    def test_prior_questions_and_test_ingredients_are_excluded(self):
        blind = example('en', 'test', 'Held prompt', '', rubric='A private rule')
        old = dict(blind=[blind], validation=[], test=[], train=[
            example('en', 'test', 'Held prompt', 'old reference'),
            example('en', 'test', 'A new question', 'Use endive here.'),
            example('en', 'test', 'Useful?', 'Only this turn remains.'),
        ])
        rows, counts = assemble(old)
        self.assertEqual(counts, {'reserved question': 1, 'reserved ingredient': 1})
        self.assertEqual(rows['blind'], [blind])
        self.assertEqual(rows['train'][-1]['answer'], 'Only this turn remains.')
        self.assertFalse(any('A private rule' in str(row) for row in rows['train']))
