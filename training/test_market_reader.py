import unittest

import torch

from market_course import generate, phrases, vocabulary
from market_fit import metrics
from market_reader import FLAGS, Reader, batches, inputs, predict
from span_fit import marginal
from test_answer_spans import vocabulary as tokenizer


class ReaderTests(unittest.TestCase):
    def setUp(self):
        self.rows = list(generate('train', vocabulary()['train'], phrases(), 3))
        tok = tokenizer()
        self.data = [inputs(r['messages'], tok) for r in self.rows]

    def test_padding_and_gradient(self):
        _, tensors = next(batches(self.data, [0, 2, 4, 12], 4))
        reader = Reader(16).eval()
        scores = reader(*tensors)
        labels = torch.zeros_like(scores, dtype=torch.bool)
        for i, j in enumerate((0, 2, 4, 12)):
            choices = self.data[j][1]
            labels[i, choices.index(self.rows[j]['answer'])] = True
            self.assertTrue(torch.isneginf(scores[i, len(choices):]).all())
        marginal(scores, labels).backward()
        self.assertGreater(reader.words.weight.grad.abs().sum(), 0)
        self.assertEqual(reader.words.weight.grad[0].abs().sum(), 0)

    def test_same_predictions_independent_of_padding(self):
        head = Reader(16)
        together = predict(head, self.data)
        single = predict(head, self.data[2:3])
        self.assertEqual(single[0], together[2])
        self.assertTrue(all(x in row[1] for x, row in zip(together, self.data, strict=True)))

    def test_user_opening_and_role_membership(self):
        for (keys, flags, spans, links), names in self.data:
            self.assertEqual(len(spans), len(names))
            self.assertEqual(len(keys), len(flags))
            self.assertEqual(links.size(1), len(FLAGS))
            for role in ('opening', 'question', 'update'):
                self.assertTrue(flags[:, FLAGS.index('from_'+role)].any())

    def test_one_wrong_number_breaks_one_pair(self):
        answers = [r['answer'] for r in self.rows]
        self.assertEqual(metrics(self.rows, answers)['all']['both'], 18)
        answers[next(i for i, r in enumerate(self.rows) if r['missing'])] = '١٩'
        stats = metrics(self.rows, answers)['all']
        self.assertEqual(stats['both'], 17)
        self.assertEqual(stats['digits_when_missing'], 1)
        self.assertEqual(stats['missing'], stats['abstained']+1)
        with self.assertRaises(ValueError):
            metrics(self.rows[:-1], answers[:-1])
