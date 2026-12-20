import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import Mock

import torch

from answer_spans import prepare
from dialogues import conversation
from linked_fit import LinkedHead, batch, frozen, link_inputs, metrics, predict
from span_fit import marginal
from test_answer_spans import vocabulary


class LinkedTests(unittest.TestCase):
    def test_label_changes_do_not_affect_predictions_or_features(self):
        row = dict(messages=conversation('Weight?', 'Rice = 25 g'), lang='en', topic='weight',
                   record=1, side=0, answer='25')
        short = dict(row, messages=conversation('Rice?'), answer='Rice')
        data = list(prepare([row, dict(row, topic='choice', answer='Rice', record=8, side=1),
                             short], vocabulary()))
        links = link_inputs(data)
        self.assertTrue(torch.equal(links[0], links[1]))
        vector = torch.randn(2, len(data[0]['words']), 8)
        features = [vector, vector, vector[:, :1]]
        head = LinkedHead(size=8, width=8).eval()
        inputs, labels = batch(data, features, links, [0, 1, 2])
        scores = head(*inputs)
        torch.testing.assert_close(scores[0], scores[1])
        self.assertTrue(torch.isneginf(scores[2, 1:]).all())
        marginal(scores, labels).backward()
        self.assertTrue(head.links[0].weight.grad.abs().sum() > 0)
        answers = predict(head, data, features, links, [0, 1, 2])
        self.assertEqual(answers[0], answers[1])
        self.assertEqual(answers[2], 'Rice')
        with self.assertRaises(ValueError):
            head(*inputs[:-1], inputs[-1][:, :-1])

    def test_cache_read_is_strict(self):
        with TemporaryDirectory() as d:
            folder = Path(d)
            marker = folder/'words-0.json'
            marker.write_text('{}')
            with self.assertRaises(ValueError):
                frozen(folder, [{}], Mock(), 'untrusted')
            self.assertEqual(list(folder.iterdir()), [marker])

    def test_missing_number_tracked_separately(self):
        row = dict(group='ar-recorded', answer='13', record=1, side=0)
        data = [row, dict(row, answer='غير معروف', side=1)]
        stats = metrics(data, [0, 1], ['13', 'وزن ٨'], set())['all']
        self.assertEqual(stats['visible_correct'], 1)
        self.assertEqual(stats['missing_correct'], 0)
        self.assertEqual(stats['digits_when_missing'], 1)
        self.assertEqual(stats['both'], 0)
