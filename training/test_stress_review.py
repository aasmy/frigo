from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from experiment import digest, write
from seal_turns import conversations
from stress_review import check


class PanelTests(unittest.TestCase):
    def test_reject_modified_conversations_even_with_matching_manifest(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            vocab = root/'tokens'
            vocab.write_text('tokens')
            text = root/'input'
            lines = ['choice|en|A or B|Only A|Only B|Which?|A|B',
                     'choice|ar|س أو ص|بس س|بس ص|شو؟|س|ص']
            text.write_text('\n'.join(lines), encoding='utf8')
            cases = root/'cases.json'
            rows = conversations(lines)
            manifest = root/'manifest.json'
            for i in range(2):
                write(cases, rows)
                write(manifest, dict(purpose='evaluation only', source=digest(text),
                                     vocabulary=digest(vocab), cases=digest(cases), code={}))
                if i == 0:
                    self.assertEqual(check(text, root, digest(manifest), vocab), rows)
                    rows[0]['answer'] = 'B'
                else:
                    with self.assertRaisesRegex(ValueError, 'reconstruction'):
                        check(text, root, digest(manifest), vocab)
