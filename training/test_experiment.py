import tempfile
import unittest
from pathlib import Path

from experiment import finish_run, start_run, verify, write


class EvidenceTests(unittest.TestCase):
    def test_require_complete_evaluation_and_detect_changed_files(self):
        with tempfile.TemporaryDirectory() as temp:
            base = Path(temp) / 'base'
            out = Path(temp) / 'run'
            base.mkdir()
            out.mkdir()
            weights = base / 'model.safetensors'
            weights.write_bytes(b'fixture')
            row = dict(lang='en', topic='meal')
            splits = {key: [row] for key in ('train', 'validation', 'test')}
            start_run(out, base, splits, {'seed': 47})
            self.assertFalse((out / 'hashes.json').exists())
            (out / 'adapter').mkdir()
            (out / 'adapter/adapter_model.safetensors').write_bytes(b'example')
            write(out / 'adapter/adapter_config.json', {})
            score = dict(completed=1, loss=1, numeric_matches=0)
            write(out / 'metrics.json', dict(
                counts={k: 1 for k in splits}, baseline=2, selected_epoch=1, peak_bytes=99,
                seconds=2, epochs=[dict(train=1, validation=1)], base=score, adapted=score))
            write(out / 'base.json', [dict(**row, ended=True, reply='example')])
            write(out / 'adapted.json', [])
            with self.assertRaisesRegex(ValueError, 'inconsistent'):
                finish_run(out)
            self.assertFalse((out / 'hashes.json').exists())
            write(out / 'adapted.json', [dict(**row, ended=True, reply='example')])
            finish_run(out)
            verify(out, base)
            self.assertIn('Not evaluated', (out / 'REPORT.md').read_text(encoding='utf8'))
            weights.write_bytes(b'changed')
            with self.assertRaisesRegex(ValueError, 'Input mismatch'):
                verify(out, base)
            write(out / 'test.json', [])
            with self.assertRaisesRegex(ValueError, 'File mismatch'):
                verify(out)
