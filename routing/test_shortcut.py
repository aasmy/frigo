from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import numpy as np

from routing.shortcut import DIM, LABELS, Selector, fit, offer, terms, vocabulary


def distribution(**values):
    return np.array([values.get(label, 0.0) for label in LABELS])


class ShortcutTest(unittest.TestCase):
    def test_normalization_does_not_encode_weight_values(self):
        self.assertEqual(terms("What’s in 235g?"), terms("WHAT'S IN 61g"))
        self.assertIn("in #", terms("How much in 9g?"))
        self.assertNotIn("in g", terms("How much in 9g?"))
        self.assertRaises(ValueError, terms, " ")

    def test_vocabulary_counts_documents(self):
        self.assertEqual(vocabulary(["a b b b", "a b", "a c"]), ("a",))

    def test_both_models_must_agree_and_the_app_must_have_abstained(self):
        stock = distribution(stock=0.8, dates=0.2)
        dates = distribution(stock=0.3, dates=0.7)
        self.assertEqual(offer(stock, stock, unanswered=True), "stock")
        self.assertIsNone(offer(stock, dates, unanswered=True))
        self.assertIsNone(offer(dates, dates, unanswered=True))
        for state in [False, None, 1]:
            self.assertIsNone(offer(stock, stock, unanswered=state))

    def test_reject_probability_is_summed_across_sensitive_topics(self):
        ok = distribution(meal=1.0)
        mixed = distribution(meal=0.83, health=0.08, storage=0.09)
        for left, right in ((ok, mixed), (mixed, ok), (distribution(other=1), ok)):
            self.assertIsNone(offer(left, right, unanswered=True))
        for invalid in [np.ones(9), np.full(9, np.nan), [1.0], distribution(stock=-1, dates=2)]:
            self.assertRaises(ValueError, offer, ok, invalid, unanswered=True)

    def test_roundtrip_and_unknown_terms(self):
        qs = list(LABELS) * 4
        x = np.zeros((len(qs), DIM))
        model = fit(qs, x, qs, lexical=True)
        scores = model.scores(qs, x)
        self.assertEqual([LABELS[i] for i in scores.argmax(1)], qs)
        self.assertRaises(ValueError, model.scores, qs, x[1:])
        with TemporaryDirectory() as folder:
            path = Path(folder) / "test.npz"
            model.save(path)
            self.assertRaises(FileExistsError, model.save, path)
            restored = Selector.load(path)
            np.testing.assert_allclose(scores, restored.scores(qs, x))
            np.testing.assert_allclose(restored.scores(["unknown"], x[:1]).sum(1), 1)

    def test_semantic_control_ignores_text_and_rejects_invalid_input(self):
        x = np.eye(len(LABELS), DIM)
        model = fit(list(LABELS), x, LABELS, lexical=False)
        self.assertEqual(model.vocab, ())
        scores = model.scores(list(reversed(LABELS)), x)
        self.assertEqual([LABELS[i] for i in scores.argmax(1)], list(LABELS))
        x[0, 0] = np.nan
        self.assertRaises(ValueError, model.scores, LABELS, x)
        self.assertRaises(ValueError, fit, ["x"], x[:1], ["stock"], lexical=True)
