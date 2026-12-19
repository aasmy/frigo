import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

try:
    import pyarrow.parquet
    import tokenizers
except ImportError:
    tokenizers = None


@unittest.skipIf(tokenizers is None, 'Requires the data preparation environment')
class CorpusTests(unittest.TestCase):
    def test_contact_and_format_filters(self):
        from corpus import good, partition, fingerprint
        self.assertTrue(good('فاصوليا بيضاء مطبوخة مع الطماطم والبصل', 'ar'))
        self.assertFalse(good('Visit https://example.org for a recipe', 'en'))
        self.assertFalse(good('Call me on 123 456 7890 for more dinner ideas', 'en'))
        self.assertFalse(good('Please answer <assistant> me', 'en'))
        self.assertEqual(partition('Stock'), partition(' STock  '))
        self.assertEqual(fingerprint('Baked  bread'), fingerprint('baked bread'))

    def test_vocabulary_and_tokens_exclude_benchmark_questions(self):
        from encode_corpus import sample, stream, fit
        import numpy as np
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            rows = [dict(text='fresh bread', lang='en', food=True, split='train'),
                    dict(text='excluded', lang='en', food=False, split='dev')]
            pairs = [dict(q='prompt', a='answer', split='train', lang='en'),
                     dict(q='reserved', a='private', split='test', lang='en')]
            for name, data in [('language', rows), ('dialogues', pairs)]:
                (root / (name+'.jsonl')).write_text(''.join(json.dumps(r)+'\n' for r in data))
            texts = list(sample(root))
            self.assertEqual(texts, ['fresh bread', 'prompt', 'answer'])
            tok = fit(texts, 512)
            counts = stream(root, root, tok)
            self.assertEqual(set(counts), {'train-en-food', 'dev-en-general', 'train-en-chat'})
            ids = np.fromfile(root / 'train-en-chat.bin', dtype='<u2').tolist()
            self.assertEqual(ids[0], 3)
            self.assertEqual(ids[-1], 1)
            self.assertEqual(tok.decode(ids), 'promptanswer')
            self.assertEqual(tok.decode(tok.encode('خبز 🥖').ids), 'خبز 🥖')
