import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

try:
    import pyarrow
    import tokenizers
except ImportError:
    tokenizers = None


@unittest.skipIf(tokenizers is None, 'Requires corpus dependencies')
class BilingualTests(unittest.TestCase):
    def test_pairs_have_separate_rubrics(self):
        from bilingual import checks, key, turns
        cases = list(checks())
        self.assertEqual(len(set(map(key, cases))), 30)
        self.assertFalse(set(map(key, cases)) & set(map(key, turns())))
        for a, b in zip(cases[::2], cases[1::2], strict=True):
            self.assertEqual((a['lang'], b['lang']), ('en', 'ar'))
            self.assertEqual(a['rubric'], b['rubric'])
            for case in (a, b):
                self.assertFalse(case['answer'])
                self.assertNotIn(case['rubric'], str(case['messages']))

    def test_followups_have_the_previous_answer(self):
        from bilingual import turns
        rows = list(turns())
        self.assertEqual(len(rows), 48)
        for a, b in zip(rows[::2], rows[1::2], strict=True):
            self.assertEqual(a['messages'], b['messages'][:2])
            self.assertEqual(b['messages'][2], {'role': 'assistant', 'content': a['answer']})
            self.assertEqual(b['messages'][3]['role'], 'user')

    def test_no_test_answers_or_unrelated_community_data(self):
        from bilingual import public_dialogue, blind
        with TemporaryDirectory() as tmp:
            folder = Path(tmp)
            base = dict(lang='en', food=True, q='What is in the dressing?',
                        a='A little olive oil and lemon juice.')
            rows = [dict(**base, source=s, split=k, ref=str(i))
                    for i, (s, k) in enumerate([('cooking', 'dev'), ('cooking', 'train'),
                                                ('annotations', 'train'), ('reserved', 'test')])]
            (folder/'dialogues.jsonl').write_text(''.join(json.dumps(r)+'\n' for r in rows))
            self.assertEqual([r['ref'] for r in public_dialogue(folder)], ['1'])
            case, = blind(folder)
            self.assertEqual((case['ref'], case['answer']), ('3', ''))
            self.assertNotIn(base['a'], str(case))
