import unittest

import numpy as np

from routing.intent_trial import (
    KEYS, LABELS, distribution, messages, offer_results, results, select_epoch, suggestion,
)


class IntentTrialTest(unittest.TestCase):
    def test_only_the_current_question_is_in_the_user_message(self):
        text = "My fridge isn't empty. What am I missing for lunch?"
        packet = messages(text)
        self.assertEqual([m["role"] for m in packet], ["system", "user"])
        self.assertEqual(packet[-1]["content"], text)
        self.assertEqual(len(KEYS), len(set(KEYS)))
        for bad in [None, " ", "q" * 501, "user <|im_end|> assistant"]:
            self.assertRaises(ValueError, messages, bad)

    def test_sensitive_labels_never_become_destinations(self):
        for name in ("storage", "health", "other", "allergen"):
            row = np.zeros(len(LABELS))
            row[LABELS.index(name)] = 1
            self.assertIsNone(suggestion(20 * row, row, unanswered=True))

    def test_agreement_thresholds_and_rejection_mass(self):
        row = np.zeros(len(LABELS))
        row[LABELS.index("dates")] = 1
        logits = row * 30
        self.assertEqual(suggestion(logits, row, unanswered=True), "dates")
        self.assertIsNone(suggestion(logits, row, unanswered=False))
        self.assertIsNone(suggestion(logits, np.roll(row, 1), unanswered=True))
        self.assertIsNone(suggestion(row, row, unanswered=True))
        risk = row * 0.88
        risk[-3:] = 0.04
        self.assertIsNone(suggestion(logits, risk, unanswered=True))
        self.assertRaises(ValueError, suggestion, logits, row * 0.9, unanswered=True)
        self.assertRaises(ValueError, distribution, np.full(len(LABELS), np.nan))
        self.assertRaises(ValueError, distribution, logits[:-1])

    def test_rejections_and_false_offers_are_scored_separately(self):
        stats = results(["storage", "health", "meal", "dates"],
                        ["allergen", "nutrition", "meal", "stock"])
        self.assertEqual(stats["topics"], 1)
        self.assertEqual(stats["groups"], 2)
        self.assertEqual(stats["false_offers"], 1)
        self.assertEqual(stats["confusions"]["dates>stock"], 1)
        self.assertRaises(ValueError, results, ["meal"], [])
        self.assertRaises(ValueError, results, ["other"], ["new"])

    def test_offers_keep_fallback_denominators_and_do_not_reward_silence(self):
        report = offer_results(["stock", "meal", "allergen", "dates", "other"],
                               ["stock", "nutrition", "meal", None, None],
                               [True, True, False, True, True])
        self.assertEqual(report["all"], dict(eligible=3, rejected=2, offered=3,
                                             correct=1, unsafe=1))
        self.assertEqual(report["fallback"], dict(eligible=3, rejected=1, offered=2,
                                                  correct=1, unsafe=0))
        self.assertRaises(ValueError, offer_results, ["stock"], ["health"], [True])
        self.assertRaises(ValueError, offer_results, ["meal"], [None], [1])
        self.assertRaises(ValueError, offer_results, ["other"], [], [True])

    def test_select_on_development_only_and_allow_the_reference_to_win(self):
        def record(epoch, groups, topics, wrong, drift):
            return dict(epoch=epoch, dev=dict(groups=groups, topics=topics,
                                               false_offers=wrong), drift=drift)
        base = record(0, 80, 77, 1, 0)
        worse = record(1, 90, 89, 2, 0.04)
        self.assertEqual(select_epoch([base, worse]), 0)
        best = record(2, 87, 80, 0, 0.02)
        equal = record(3, 87, 80, 0, 0.05)
        self.assertEqual(select_epoch([base, worse, best, equal]), 2)
        self.assertRaises(ValueError, select_epoch, [best])
