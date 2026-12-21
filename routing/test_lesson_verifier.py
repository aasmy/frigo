import unittest

import numpy as np

from routing.lesson_search import LABELS
from routing.lesson_verifier import evidence, verify


class LessonVerificationTest(unittest.TestCase):
    def test_subject_and_failure_are_both_required(self):
        self.assertEqual(evidence("Why is my vegetable stock bitter?"), "broth")
        self.assertEqual(evidence("Why is my chicken stock bitter?"), "other")
        self.assertEqual(evidence("Why is my vegetable stock dark?"), "other")
        self.assertEqual(evidence("Can I mask bitter vegetable stock?"), "other")

    def test_disagreement_never_creates_an_alternative_identifier(self):
        a = np.eye(len(LABELS))[LABELS.index("oven")]
        b = np.eye(len(LABELS))[LABELS.index("purpose")]
        result = verify("Why season my cast iron skillet in the oven?", a, b)
        self.assertEqual(result["agreement"], "other")
        self.assertEqual(result["either"], "oven")
        self.assertEqual(result["lexical_checked"], "other")
        self.assertEqual(result["semantic_checked"], "oven")

    def test_unsupported_and_mixed_requests(self):
        for q in [
            "How do I restore the chipped enamel on my skillet?",
            "Can I use a charcoal grill inside?",
            "Which potatoes work for fries if I have an allergy?",
            "How hot should the oven be when seasoning a skillet?",
            "How do I prevent pizza bubbles and dice juicy tomatoes?",
            "How do I encourage more air pockets in pizza dough?",
        ]:
            self.assertEqual(evidence(q), "other", q)
