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
    def test_expansion_is_disjoint_and_keeps_the_original_split(self):
        import pyarrow as pa
        from corpus import articles, partition
        from expand_language import novelty
        with TemporaryDirectory() as tmp:
            path = Path(tmp)/'input.parquet'
            body = 'It was a quiet morning and the town was still asleep. ' * 70
            pyarrow.parquet.write_table(pa.table({
                'id': ['3', '4', '5', '7'],
                'title': ['Town', 'Park', 'Bread', 'Shop'],
                'text': [body, body + ' A new bakery.', body, 'https://example.org '+body],
            }), path)
            prior = list(articles(path, 'en', 'fixture'))
            extra = list(articles(path, 'en', 'fixture', remaining=True))
            self.assertEqual([r['ref'] for r in prior], ['3', '5'])
            self.assertEqual([r['ref'] for r in extra], ['4'])
            self.assertEqual(extra[0]['split'], partition('en:Park'))
            self.assertEqual(novelty(prior[0]), novelty(extra[0]))
            self.assertGreater(len(extra[0]['text']), len(prior[0]['text']))

    def test_expansion_reserves_dialogue_answers_as_well_as_questions(self):
        from expand_language import dialogue_openings, novelty
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            pair = dict(q='What is it?', a='Food ' * 80)
            (root/'dialogues.jsonl').write_text(json.dumps(pair))
            excluded = set(dialogue_openings(root))
            self.assertIn(novelty({'text': pair['q']}), excluded)
            self.assertIn(novelty({'text': pair['a'] + 'More text'}), excluded)

    def test_expansion_preserves_vocabulary_and_development_bytes(self):
        from encode_corpus import fit
        from expand_language import checked, encode
        from experiment import digest, read, write
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            old, new, out = (root/n for n in ('old', 'new', 'out'))
            old.mkdir()
            new.mkdir()
            fit(['fruit', 'bread'], 512).save(str(old/'tokenizer.json'))
            (old/'dev-ar-general.bin').write_bytes(b'\x01\x00')
            write(old/'counts.json', {'dev-ar-general': 1})
            rows = [dict(lang=lang, food=food, split='train', text='a test')
                    for lang in ('en', 'ar') for food in (True, False)]
            (new/'language.jsonl').write_text(''.join(json.dumps(r)+'\n' for r in rows))
            (new/'dialogues.jsonl').touch()
            for folder in (old, new):
                write(folder/'hashes.json', {p.name: digest(p) for p in folder.iterdir()})
            encode(old, new, out)
            for name in ('tokenizer.json', 'dev-ar-general.bin'):
                self.assertEqual(digest(old/name), digest(out/name))
            self.assertEqual(len(read(out/'counts.json')), 5)
            with self.assertRaises(ValueError):
                checked(out, '../old/tokenizer.json', {})
            with self.assertRaises(ValueError):
                checked(out, 'tokenizer.json', {'tokenizer.json': 'changed'})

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
