from collections import Counter
import re
import unittest

from boundaries import normalize
from pathlib import Path
from lessons import build, cards, render, ACTIONS


class LessonTests(unittest.TestCase):
    def test_separation_and_balance(self):
        data = build()
        lines = Path(__file__).with_name('kitchen_cases.txt').read_text('utf-8-sig')
        questions = {normalize(r.split('|')[3]) for r in lines.splitlines() if r and not r.startswith('#')}
        sources = set()
        for split, size in [('test', 120), ('dev', 72), ('train', 1728)]:
            group = data[split]
            self.assertEqual(len(group), size)
            counts = Counter((r['action'], r['lang']) for r in group)
            self.assertEqual(set(counts.values()), {size//12})
            self.assertEqual(len(counts), 12)
            texts = {normalize(r['question']) for r in group}
            ids = {c['fdc'] for c in cards() if c['split'] == split}
            self.assertFalse(questions & texts)
            self.assertFalse(sources & ids)
            questions.update(texts)
            sources.update(ids)

    def test_exact_references_and_alternatives(self):
        for c in cards():
            self.assertEqual(render(c, 'start'), c['prep'])
            self.assertEqual(render(c, 'finish'), c['serve'])
            self.assertIn(c['alternative'], render(c, 'swap'))
            self.assertNotRegex(render(c, 'swap'), r'\b'+re.escape(c['extra'])+r'\b')
            for action in ACTIONS:
                self.assertEqual('USDA FDC' in render(c, action), action == 'raw')
            self.assertIn(str(c['fdc']), render(c, 'raw'))
            with self.assertRaises(ValueError):
                render(c, 'unknown')

    def test_history_is_a_previous_reply_only(self):
        for rows in build().values():
            for row in rows:
                if row['history']:
                    self.assertEqual(len(row['history']), 2)
                    self.assertNotEqual(row['history'][1], row['answer'])
                self.assertNotIn('{', row['question'])
