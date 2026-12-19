import unittest

from dialogues import datasets


class ConversationTests(unittest.TestCase):
    def test_no_prompt_or_food_record_overlap(self):
        for variant in (False, True):
            prompts, records = set(), set()
            for group in datasets(variant).values():
                questions = {r['messages'][-1]['content'] for r in group}
                # Short follow-ups can recur, but never with the same history.
                messages = {tuple(m['content'] for m in r['messages'][1:]) for r in group}
                self.assertTrue(questions)
                self.assertFalse(prompts & messages)
                prompts.update(messages)
                foods = {r['record'] for r in group if 'record' in r}
                self.assertFalse(records & foods)
                records.update(foods)
                self.assertEqual({r['lang'] for r in group}, {'en', 'es', 'ar'})

    def test_conversation_experiment_excludes_numeric_templates(self):
        mixed, chat = datasets(), datasets(True)
        self.assertEqual(len(mixed['train']), 163)
        self.assertTrue(all('record' not in r for g in chat.values() for r in g))
        self.assertEqual(chat['test'], [r for r in mixed['test'] if 'record' not in r])
        for group in mixed.values():
            for row in group:
                roles = [m['role'] for m in row['messages']]
                self.assertIn(roles, [['system', 'user'], ['system', 'user', 'assistant', 'user']])
                self.assertTrue(row['answer'].strip())
