from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from safetensors.torch import save_file
import torch

from experiment import digest, write
from linked_fit import LinkedHead, code
from linked_review import linked


class RestoreLinkedTests(unittest.TestCase):
    def test_only_frozen_weights_on_the_same_reference(self):
        with TemporaryDirectory() as directory:
            folder = Path(directory)
            weights = folder/'linked.safetensors'
            settings = folder/'settings.json'
            report = folder/'report.json'
            head = LinkedHead()
            save_file(head.state_dict(), str(weights))
            write(settings, dict(reference='same', code=code()))
            write(report, dict(weights=digest(weights), settings=digest(settings)))
            signature = digest(report)
            other = linked(folder, signature, 'same')
            self.assertFalse(other.training)
            torch.testing.assert_close(head.state_dict(), other.state_dict())
            for sig, reference in [(signature, 'different'), ('changed', 'same')]:
                with self.assertRaises(ValueError):
                    linked(folder, sig, reference)
            weights.write_bytes(b'changed')
            with self.assertRaises(ValueError):
                linked(folder, signature, 'same')
