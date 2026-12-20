import json
import unittest
from unittest.mock import Mock

from routing.audit_routes import audit, read_turns, score


class RoutingAuditTests(unittest.TestCase):
    def test_blind_comparisons_keep_safety_and_app_results_distinct(self):
        panel = ["a|new|health|Trouble breathing", "a|new|storage|Spoiled food",
                 "b|new|meal|Vegetable soup"]
        with self.assertRaises(ValueError):
            read_turns(panel + ["c|pass|meal|Boil pasta"])
        before, after = Mock(), Mock()
        before.route.side_effect = [{"other"}, {"health"}, {"recipe"}]
        after.route.side_effect = [{"health"}, {"storage"}, {"recipe"}]
        result = audit(read_turns(panel), before, after)["counts"]
        self.assertEqual(result["new"]["total"], 3)
        self.assertEqual(result["safety"]["candidate"], 2)
        self.assertEqual(result["safety"]["prior"], 0)
        self.assertNotIn("pass", result)

    def test_only_first_failure_in_each_conversation_is_counted_once(self):
        rows = read_turns(["a|first|stock|Saved milk?",
                           "a|pass|meal|Make pancakes",
                           "a|later|dates|Expiry?",
                           "b|first|shopping|My list?"])
        left, right = Mock(), Mock()
        left.route.side_effect = [{"pantry"}, {"recipe"}, {"other"}, {"pantry"}]
        right.route.side_effect = [{"stock"}, {"health"}, {"dates"}, {"pantry"}]
        result = audit(rows, left, right)
        counts = result["counts"]
        self.assertEqual(counts["total"], dict(total=4, prior=1, candidate=2,
                         prior_family=3, candidate_family=3, gained=2, lost=1))
        self.assertEqual(counts["first"]["candidate"], 1)
        self.assertEqual(counts["first"]["total"], 2)
        self.assertNotIn("milk", json.dumps(result))

    def test_cross_topic_routes_and_broad_labels_are_not_exact_hits(self):
        self.assertEqual(score("storage", {"health"}), dict(exact=False, family=True))
        self.assertEqual(score("meal", {"cook", "pantry"}), dict(exact=False, family=False))
        self.assertFalse(score("nutrition", {"label"})["exact"])
        self.assertTrue(score("meal", {"recipe", "cook"})["exact"])
        for bad in [set(), {"unsupported"}]:
            with self.assertRaises(ValueError):
                score("health", bad)

    def test_rejects_inconsistent_or_duplicate_panels(self):
        start = "a|first|stock|Any milk?"
        for lines in [[], ["x"], ["a|later|stock|Milk"], [start, "a|first|dates|Date"],
                      [start, "b|pass|stock|ANY MILK!"], ["a|pass|other|???"],
                      ["a|pass|unknown|Question"]]:
            with self.assertRaises(ValueError):
                read_turns(lines)
