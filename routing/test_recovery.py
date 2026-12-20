from pathlib import Path
import tempfile
import unittest

import numpy as np

from routing.dialogue import DIM, LABELS
from routing.recovery import (DESTINATIONS, OUTPUTS, Recovery, choice, fit,
                              majority_choice, target)


class RecoveryTests(unittest.TestCase):
    def test_unsupported_and_sensitive_topics_have_no_destination(self):
        for label in ("storage", "allergen", "health", "other"):
            self.assertEqual(target(label), "reject")
        with self.assertRaises(ValueError):
            target("unrecognized")

    def test_existing_answers_and_ambiguous_scores_never_get_replaced(self):
        for name in DESTINATIONS:
            scores = np.zeros(len(OUTPUTS))
            scores[OUTPUTS.index(name)] = 0.9
            other = np.zeros(len(LABELS))
            other[LABELS.index(name)] = 1
            self.assertEqual(choice(scores, other, unanswered=True), name)
            self.assertIsNone(choice(scores, other, unanswered=False))
            self.assertIsNone(choice(scores, np.roll(other, 1), unanswered=True))
            self.assertIsNone(choice(scores * 0.8, other, unanswered=True))
            for index, label in enumerate(OUTPUTS):
                if label != name:
                    conflict = scores.copy()
                    conflict[index] = 0.11
                    self.assertIsNone(choice(conflict, other, unanswered=True))

    def test_invalid_inputs_fail_closed(self):
        scores = np.zeros(len(OUTPUTS))
        for ref in (np.full(len(LABELS), np.nan), np.ones(len(LABELS)), np.eye(2)):
            with self.assertRaises(ValueError):
                choice(scores, ref, unanswered=True)
            with self.assertRaises(ValueError):
                majority_choice(scores, ref, unanswered=True)
        with self.assertRaises(ValueError):
            fit(np.zeros((3, DIM)), LABELS[:3])
        with self.assertRaises(ValueError):
            Recovery(np.eye(4), scores)

    def test_majority_needs_unique_agreement_and_no_veto(self):
        for name in DESTINATIONS:
            scores = np.zeros(len(OUTPUTS))
            scores[OUTPUTS.index(name)] = 0.6
            other = np.zeros(len(LABELS))
            other[LABELS.index(name)] = 0.51
            other[LABELS.index("other")] = 0.49
            self.assertEqual(majority_choice(scores, other, unanswered=True), name)
            self.assertIsNone(choice(scores, other, unanswered=True))
            for answered in (False, None, 1):
                self.assertIsNone(majority_choice(scores, other, unanswered=answered))
            tied = scores.copy()
            tied[(OUTPUTS.index(name) + 1) % len(DESTINATIONS)] = 0.6
            self.assertIsNone(majority_choice(tied, other, unanswered=True))
            self.assertIsNone(majority_choice(scores, np.roll(other, 1), unanswered=True))
            split = np.where(other > 0, 0.5, 0)
            self.assertIsNone(majority_choice(scores, split, unanswered=True))
            for rejection in (0.21, 0.9):
                scores[OUTPUTS.index("reject")] = rejection
                self.assertIsNone(majority_choice(scores, other, unanswered=True))

    def test_saved_parameters_are_immutable_and_replayable(self):
        vectors = np.eye(len(LABELS), DIM)
        model = fit(vectors, LABELS)
        original = model.scores(vectors)
        self.assertEqual([OUTPUTS[i] for i in original.argmax(1)],
                         [target(label) for label in LABELS])
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "recovery.npz"
            model.save(path)
            np.testing.assert_array_equal(original, Recovery.load(path).scores(vectors))
            with self.assertRaises(FileExistsError):
                model.save(path)
            with self.assertRaises(ValueError):
                model.scores(np.full((1, DIM), np.nan))
