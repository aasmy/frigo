import unittest

import torch

from measurement_cards import request
from request_fit import Request, choose, encode, practice, variants


class RequestTests(unittest.TestCase):
    slots = [('A', 'protein', '1'), ('A', 'fat', '2'),
             ('B', 'protein', '3'), ('B', 'carbohydrate', '4')]

    def test_one_visible_match_by_tag_and_field_only(self):
        self.assertEqual(choose(0, self.slots, 1, 0, 1), 2)
        self.assertEqual(choose(0, self.slots[::-1], 1, 0, 1), 1)
        self.assertEqual(choose(0, self.slots[:2]*2, 0, 0, 1), 4)
        for outputs in [(1, 1, 1), (1, 0, 0), (2, 0, 1), (0, 4, 1), (0, -1, 1)]:
            self.assertEqual(choose(0, self.slots, *outputs), 4)

    def test_hidden_and_visible_examples_have_same_question_target(self):
        q = request(0, 'A', '1004', 0)
        visible = q, 0, self.slots
        absent = q, 0, [self.slots[0], ('A', 'dietary fiber', '1'), *self.slots[2:]]
        self.assertEqual(practice([visible], [1]), practice([absent, visible], [4, 1]))
        with self.assertRaises(ValueError):
            practice([visible, absent], [1, 1])

    def test_scope_changes_without_losing_the_original_field(self):
        cases = dict(variants('مثال', 1, 1, 0))
        self.assertEqual(cases['خانة ب: بروتين'], (1, 0, 1))
        self.assertEqual(cases['لا تجاوب. خانة ب: بروتين'], (1, 0, 0))
        self.assertEqual(cases['خانة ب: بروتين مع دهون'], (1, 4, 0))
        self.assertEqual(cases['خانة ب و أ: بروتين'], (2, 0, 0))

    def test_no_random_evidence_from_unknown_words(self):
        model = Request(4).eval()
        x = encode(['A protein', 'A other protein'], {'a': 2, 'protein': 3})
        for head in model(x):
            torch.testing.assert_close(head[0], head[1])
