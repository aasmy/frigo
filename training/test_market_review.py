import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from safetensors.torch import save_file

from experiment import digest, write
from market_fit import SIZES, PASSES, code
from market_reader import Reader
from market_review import restore, score_edits


class ReviewTests(unittest.TestCase):
    def test_regression_scores_keep_unreachable_targets(self):
        rows = [dict(lang='ar', topic='weight', kitchen=1, side=0, answer='٢٠'),
                dict(lang='ar', topic='weight', kitchen=1, side=1, answer='غير معروف')]
        data = [(None, ['20']), (None, ['٢٩'])]
        stats = score_edits(rows, data, ['20', '٢٩'], set())['all']
        self.assertEqual(stats['literal'], 0)
        self.assertEqual(stats['reachable'], 1)
        self.assertEqual(stats['correct'], 1)
        self.assertEqual(stats['digits_when_missing'], 1)
        self.assertEqual(stats['both'], 0)

    def test_refuse_incomplete_or_modified_trials(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            settings = root/'settings.json'
            write(settings, dict(audit='abc', code=code(), sizes=SIZES, passes=PASSES))
            trials = []
            report = root/'report.json'
            for n in SIZES:
                path = root/f'reader-{n}.safetensors'
                dev = root/f'dev-{n}.json'
                write(dev, [])
                save_file(Reader().state_dict(), str(path))
                trials.append(dict(kitchens=n, weights=digest(path), answers=digest(dev),
                                   history=[dict(epoch=e+1) for e in range(PASSES)]))
                write(report, dict(settings=digest(settings), trials=trials))
                if len(trials) == 1:
                    with self.assertRaises(ValueError):
                        restore(root, digest(report), 'abc')
            self.assertEqual(len(restore(root, digest(report), 'abc')), 2)
            path.write_bytes(b'changed')
            with self.assertRaises(ValueError):
                restore(root, digest(report), 'abc')
