from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import numpy as np

from routing.compact import Head, KINDS, LABELS, fit, offer, terms


def one(name):
    return np.array([float(k == name) for k in LABELS])


class CompactTest(unittest.TestCase):
    def test_words_and_spans_mask_numbers_and_normalize_punctuation(self):
        for kind in KINDS:
            self.assertEqual(terms("What’s in 143g?", kind), terms("what's in 8g", kind))
            self.assertRaises(ValueError, terms, "", kind)
            self.assertRaises(ValueError, terms, "x" * 501, kind)
        self.assertIn("in #", terms("What is in 41g?", "words"))
        self.assertIn("^pea", terms("Pear?", "spans"))
        self.assertIn("ear$", terms("Pear?", "spans"))
        self.assertRaises(ValueError, terms, "pear", "other")

    def test_fitting_export_and_unknown_questions(self):
        with TemporaryDirectory() as folder:
            for kind in KINDS:
                labels = list(LABELS) * 3
                head = fit(["check " + k for k in labels], labels, kind)
                path = Path(folder) / kind
                head.export(path)
                self.assertRaises(FileExistsError, head.export, path)
                saved = Head.load(path)
                for name in LABELS:
                    scores = saved.scores("check " + name)
                    self.assertEqual(LABELS[scores.argmax()], name)
                    self.assertAlmostEqual(scores.sum(), 1)
                    np.testing.assert_allclose(scores, head.scores("check " + name), atol=0.01)
                np.testing.assert_allclose(saved.scores("zzzzzzz"), 1 / len(LABELS))

    def test_invalid_parameters_rejected(self):
        self.assertRaises(ValueError, fit, ["rice"], ["meal"], "words")
        self.assertRaises(ValueError, Head, "spans", ["x"], [[np.nan] * 9], one("meal"))
        self.assertRaises(ValueError, Head, "words", ["x", "x"], np.ones((2, 9)), one("meal"))
        with TemporaryDirectory() as folder:
            path = Path(folder) / "broken"
            for raw in [b"[]", b"{}", b" " * (1024 * 1024 + 1)]:
                path.write_bytes(raw)
                self.assertRaises(ValueError, Head.load, path)

    def test_abstain_on_disagreement_sensitive_subjects_or_existing_answers(self):
        meal = one("meal")
        self.assertEqual(offer(meal, meal, unanswered=True), "meal")
        self.assertIsNone(offer(meal, meal, unanswered=False))
        for bad in [one("dates"), one("health"), 0.75 * meal + 0.25 * one("stock"),
                    0.9 * meal + 0.1 * one("allergen")]:
            self.assertIsNone(offer(meal, bad, unanswered=True))
        for name in ("health", "storage", "allergen", "other"):
            self.assertIsNone(offer(one(name), one(name), unanswered=True))
        self.assertRaises(ValueError, offer, meal, np.zeros(9), unanswered=True)
