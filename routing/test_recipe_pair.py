import unittest

import numpy as np

from routing.recipe_pair import encode_pairs, pair_features


class RecipePairTest(unittest.TestCase):
    def setUp(self):
        self.states = np.array([[[100, 0], [1, 2], [2, 2], [-100, 0], [4, 3]]])
        self.ids = [[-1, 0, 0, -1, 1]]

    def test_segment_means_ignore_special_and_padding_tokens(self):
        blocks = pair_features(self.states, self.ids)
        np.testing.assert_allclose(blocks["question"], [[.6, .8, 1]])
        np.testing.assert_allclose(blocks["joint"][:, :4], [[.6, .8, .8, .6]])
        for start in range(0, 8, 2):
            np.testing.assert_allclose(
                np.linalg.norm(blocks["joint"][:, start:start+2]), 1, atol=1e-6)
        self.assertEqual(blocks["joint"][0, -1], 1)
        other = self.states.copy()
        other[:, [0, 3]] = 123
        for name, x in pair_features(other, self.ids).items():
            np.testing.assert_array_equal(x, blocks[name])

    def test_candidate_context_survives_even_when_words_are_repeated(self):
        states = np.concatenate([self.states, self.states])
        states[1, -1] = [2, 3]
        blocks = pair_features(states, self.ids * 2)
        np.testing.assert_array_equal(*blocks["question"])
        self.assertFalse(np.allclose(*blocks["joint"]))

    def test_incomplete_or_invalid_pairs_are_rejected(self):
        for ids in ([[0] * 5], [[1] * 5], [[0, 1, 0, 1, 2]], [[0, 1]],
                    [[0, 0, 0, 0, .5]]):
            self.assertRaises(ValueError, pair_features, self.states, ids)
        bad = self.states.astype(float)
        bad[0, 1, 0] = np.nan
        self.assertRaises(ValueError, pair_features, bad, self.ids)
        self.assertRaises(ValueError, pair_features, self.states * 0, self.ids)

    def test_unpaired_input_never_reaches_the_encoder(self):
        for questions, candidates in [([], []), (["q"], []), ([" "], ["dish"]),
                                      (["q"], [None])]:
            self.assertRaises(ValueError, encode_pairs, None, questions, candidates)


if __name__ == "__main__":
    unittest.main()
