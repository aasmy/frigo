from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from experiment import digest, write
from review import check_files, score, verify_replies


class ReviewTests(unittest.TestCase):
    def test_changed_weights_and_new_files_fail_verification(self):
        with TemporaryDirectory() as tmp:
            folder = Path(tmp)
            file = folder/'candidate'
            file.write_bytes(b'test')
            write(folder/'hashes.json', {'candidate': digest(file)})
            check_files(folder)
            file.write_bytes(b'changed')
            with self.assertRaises(ValueError):
                check_files(folder)
            file.write_bytes(b'test')
            (folder/'extra').write_bytes(b'new')
            with self.assertRaises(ValueError):
                check_files(folder)

    def test_unreviewed_is_counted_and_incomplete_cannot_pass(self):
        key = [dict(id='blind-0', label='A', run='one', phase='before')]
        row = dict(label='A', reply='', ended=False, verdict='')
        data = [dict(id='blind-0', topic='external', language='en', options=[row])]
        self.assertEqual(score(data, key), [dict(run='one', phase='before', group='external',
                                                lang='en', verdict='unreviewed', count=1)])
        row['verdict'] = 'pass'
        with self.assertRaises(ValueError):
            score(data, key)
        with self.assertRaises(ValueError):
            score([], key)

    def test_misreported_completion_or_exact_match_fails(self):
        case = dict(lang='ar', topic='technique', answer='answer')
        reply = dict(lang='ar', topic='technique', reply='answer', ended=True, budget=128)
        report = dict(total=1, ended=1, exact=1, blank=0, comparisons=0, comparison_fields=0,
                      shorter_budget=0)
        verify_replies([case], [reply], report)
        for field in ('total', 'exact', 'ended'):
            with self.assertRaises(ValueError):
                verify_replies([case], [reply], {**report, field: 0})
