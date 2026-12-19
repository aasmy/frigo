from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from adapter_revision import check_base, check_capacity
from experiment import digest


class AdapterReviewTests(unittest.TestCase):
    def test_minimum_free_memory(self):
        check_capacity(5 * 1024**3)
        with self.assertRaises(InterruptedError):
            check_capacity(5 * 1024**3 - 1)

    def test_changed_base_and_missing_weights(self):
        with TemporaryDirectory() as folder:
            base = Path(folder)
            file = base/'weights.safetensors'
            file.write_bytes(b'example')
            expected = {file.name: digest(file)}
            check_base(expected, base)
            file.write_bytes(b'changed')
            with self.assertRaises(ValueError):
                check_base(expected, base)
            with self.assertRaises(ValueError):
                check_base({}, base)
            with self.assertRaises(ValueError):
                check_base({'../weights.safetensors': digest(file)}, base)
