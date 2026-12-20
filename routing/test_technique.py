import unittest

import numpy as np

from routing.technique import LABELS, decide, evidence, matrix, scores, train, vocabulary


class TechniqueTest(unittest.TestCase):
    def test_evidence_cannot_choose_between_dishes(self):
        self.assertEqual(evidence("Grainy cheese sauce"), "cheese")
        self.assertEqual(evidence("I have some cheese sauce"), "other")
        self.assertEqual(evidence("Brown mushrooms with grainy cheese sauce"), "other")

    def test_repeated_words_do_not_add_votes(self):
        vocab = vocabulary(["sticky pasta"] * 5 + ["rare phrase"])
        self.assertNotIn("rare", vocab)
        rows = matrix(["sticky pasta", "sticky sticky pasta", "help"], vocab)
        np.testing.assert_allclose(rows[0], rows[1])
        np.testing.assert_allclose(np.linalg.norm(rows, axis=1), [1, 1, 0])
        with self.assertRaises(ValueError):
            matrix(["help"], ["pasta", "pasta"])

    def test_consensus_requires_two_heads_gate_and_evidence(self):
        p = np.eye(len(LABELS))
        egg, pasta = p[LABELS.index("egg")], p[LABELS.index("pasta")]
        example = "Why are my scrambled eggs tough?"
        self.assertEqual(decide(example, egg, egg, [0, 1])["consensus"], "egg")
        for text, first, second, gate in [
            (example, egg, egg, [.21, .79]),
            (example, egg, pasta, [0, 1]),
            (example, egg, .7 * egg + .3 * pasta, [0, 1]),
            ("tough eggs", egg, egg, [0, 1]),
        ]:
            self.assertEqual(decide(text, first, second, gate)["consensus"], "other")
        for gate in ([np.nan, .9], [0, 0], [-.1, 1.1], [1]):
            with self.assertRaises(ValueError):
                decide(example, egg, egg, gate)

    def test_scores_and_input_integrity(self):
        x = np.eye(2)
        w = np.eye(2) * 1000
        np.testing.assert_allclose(scores(x, w, [0, 0], ("a", "b")), x)
        for bad in (np.eye(3), np.ones((2, 2)) * np.nan):
            with self.assertRaises(ValueError):
                scores(x, bad, [0, 0], ("a", "b"))
        with self.assertRaises(ValueError):
            train(["pasta"], np.eye(2), ["pasta"])
