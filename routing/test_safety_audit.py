import unittest

from routing.safety_audit import compare, score, specialist_target


class Head:
    def replay(self, vectors, cases):
        return ["meal", "stock", "storage", "stock"]

    def predict(self, vector, previous):
        return {1: "meal", 2: previous or "stock",
                3: "storage", 4: previous or "stock"}[vector]


class Alerts:
    def predict(self, vector):
        return {1: "personal", 2: None, 3: "allergen", 4: None}[vector]


class SafetyAuditTest(unittest.TestCase):
    def test_context_is_independent_and_resets_between_dialogues(self):
        result = compare(Head(), Alerts(), [1, 2, 3, 4], ["a", "a", "b", "c"])
        self.assertEqual(result["baseline"], ["meal", "stock", "storage", "stock"])
        self.assertEqual(result["independent"], ["health", "other", "allergen", "other"])
        self.assertEqual(result["combined"], ["health", "health", "storage", "stock"])

    def test_distinct_costs(self):
        truth = ["health", "storage", "allergen", "meal", "shopping"]
        guess = ["meal", "health", "allergen", "health", "other"]
        audit = score(["a", "a", "b", "c", "d"], truth, guess)
        self.assertEqual(audit["complete"], 2)
        self.assertEqual(audit["correct"], 2)
        self.assertEqual(audit["exact"], 1)
        self.assertEqual(audit["misses"], 1)
        self.assertEqual(audit["confused"], 1)
        self.assertEqual(audit["false_alerts"], 1)
        self.assertEqual(audit["confusion"]["health"]["other"], 1)

    def test_invalid_corpus_is_rejected(self):
        for cases in [[], ["a", "b", "a"], [""]]:
            with self.assertRaises(ValueError):
                score(cases, ["meal"] * len(cases), ["other"] * len(cases))
        with self.assertRaises(ValueError):
            score(["x"], ["stock"], [])
        with self.assertRaises(ValueError):
            specialist_target("unknown")
        self.assertEqual(specialist_target("health"), "personal")
        self.assertEqual(specialist_target("dates"), "other")
