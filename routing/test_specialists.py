from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock

import numpy as np

from routing.compare_specialists import compare, read_panel
from routing.specialists import Specialist, Specialists, TOPICS, fit


class SpecialistTest(unittest.TestCase):
    def test_paired_scores_distinguish_gains_from_lost_abstentions(self):
        prior, candidate = Mock(), Mock()
        prior.predict.side_effect = [None, None, "stock"]
        candidate.predict.side_effect = ["stock", "stock", None]
        counts = compare("pantry", prior, candidate, ["stock", "storage", "other"],
                         np.eye(3, 384))
        self.assertEqual(counts["stock"]["gained"], 1)
        self.assertEqual(counts["other"], dict(total=2, prior=1, candidate=1, gained=1, lost=1))
        self.assertEqual(counts["shopping"]["total"], 0)

    def test_panel_rejects_duplicates_and_unknown_labels(self):
        self.assertEqual(read_panel(["stock|Any eggs?"]), [("stock", "Any eggs?")])
        for lines in ([], ["stock| "], ["stoc|Any eggs?"], ["stock|Any eggs?", "other|ANY  EGGS?"]):
            with self.assertRaises(ValueError):
                read_panel(lines)

    def test_cooking_and_storage_are_separate(self):
        experts = Specialists.__new__(Specialists)
        experts.heads = {"safety": Mock()}
        risk = experts.heads["safety"].predict
        risk.return_value = "storage"
        ask = "How can we reheat leftover pizza in a pan?"
        self.assertEqual(experts.choose(ask, None, {"cook"}), "cook")
        for suffix in [" It sat out all night.", " It smells odd.", " It was in a backpack.",
                       " It was there for 6 hours.", " It looks discolored."]:
            self.assertEqual(experts.choose(ask + suffix, None, {"cook"}), "storage")
        for caution in ("personal", "allergen"):
            risk.return_value = caution
            self.assertEqual(experts.choose(ask, None, {"cook"}), caution)
        risk.return_value = None
        self.assertEqual(experts.choose("How do I keep parsley fresh in the fridge?",
                                        None, {"pantry"}), "cook")
        self.assertIsNone(experts.choose("What makes pancakes fluffier?", None, {"health"}))
        self.assertIsNone(experts.choose("How do I cook crispy chickpeas?",
                                         None, {"recipe", "nutrition"}))

    def test_flavor_adjustments_preserve_spoilage_concerns(self):
        experts = Specialists.__new__(Specialists)
        experts.heads = {"safety": Mock()}
        experts.heads["safety"].predict.return_value = "storage"
        question = "How do I mellow my tomato sauce that is too acidic?"
        self.assertEqual(experts.choose(question, None, {"cook"}), "cook")
        for extra in (" It smells bad.", " It sat out.", " The jar was open for weeks.",
                      " I forgot to refrigerate it.", " Is it safe?"):
            self.assertEqual(experts.choose(question + extra, None, {"cook"}), "storage")
        experts.heads["safety"].predict.return_value = None
        self.assertEqual(experts.choose("What can replace chives in a dip if I have none left?",
                                        None, {"pantry"}), "cook")

    def test_independent_models_and_unknown_inputs(self):
        with TemporaryDirectory() as folder:
            x = np.eye(4, 384)
            for name, labels in TOPICS.items():
                path = Path(folder) / (name + ".npz")
                np.savez(path, **fit(x, [*labels, "other"], name))
                model = Specialist(name, path)
                self.assertEqual([model.predict(v) for v in x], [*labels, None])
                self.assertIsNone(model.predict(x.mean(0)))
                self.assertIsNone(model.predict(np.full(384, np.nan)))
            with self.assertRaises(ValueError):
                Specialist("nutrition", Path(folder) / "safety.npz")
            with self.assertRaises(ValueError):
                fit(x, ["other"] * 4, "safety")

    def test_bad_weights_never_load(self):
        with TemporaryDirectory() as folder:
            path = Path(folder) / "invalid.npz"
            for w in (np.eye(4), np.full((384, 4), np.nan)):
                np.savez(path, labels=(*TOPICS["pantry"], "other"), weights=w, bias=np.zeros(4))
                with self.assertRaises(ValueError):
                    Specialist("pantry", path)

    def test_cautions_and_conflicts(self):
        experts = Specialists.__new__(Specialists)
        experts.heads = {topic: Mock() for topic in TOPICS}
        for topic, reply in zip(TOPICS, ["batch", "stock", None]):
            experts.heads[topic].predict.return_value = reply
        vector = np.zeros(384)
        ask = "What's my share of the meal?"
        self.assertEqual(experts.choose(ask, vector, {"nutrition"}), "batch")
        self.assertEqual(experts.choose(ask, vector, {"pantry"}), "stock")
        for routes in [{"pantry", "nutrition"}, {"other"}, {"cook"}, {"recipe"}]:
            self.assertIsNone(experts.choose(ask, vector, routes))
        experts.heads["safety"].predict.return_value = "personal"
        self.assertEqual(experts.choose(ask, vector, {"recipe"}), "personal")
        for routes in [{"vision"}, {"health"}, {"health", "recipe"}]:
            self.assertIsNone(experts.choose(ask, vector, routes))
        self.assertIsNone(experts.choose("طعام", vector, {"other"}))

    def test_explicit_storage_concerns_do_not_depend_on_a_prediction(self):
        experts = Specialists.__new__(Specialists)
        experts.heads = {}
        for q in ("Is soup that sat out safe?", "A fuzzy patch on the jam",
                  "The fridge lost power overnight, can I eat the fish?",
                  "The power failed last night", "This milk smells sour"):
            self.assertEqual(experts.choose(q, None, {"cook"}), "storage")
        self.assertIsNone(experts.choose("Allergy to mold", None, {"health"}))
        experts.heads = {"safety": Mock()}
        experts.heads["safety"].predict.return_value = None
        for q in ("How do I grease a cake mold?", "I left out salt when making bread"):
            self.assertIsNone(experts.choose(q, None, {"cook"}))

    def test_specific_requests_keep_safety_priority(self):
        experts = Specialists.__new__(Specialists)
        experts.heads = {"safety": Mock()}
        experts.heads["safety"].predict.return_value = None
        for prompt, kind in [("Look in our pantry for tahini", "stock"),
                             ("Where is servings per package?", "label")]:
            self.assertEqual(experts.choose(prompt, None, {"pantry"}), kind)
            self.assertIsNone(experts.choose(prompt, None, {"pantry", "nutrition"}))
            self.assertIsNone(experts.choose(prompt, None, {"health"}))

    def test_portion_intent_cannot_replace_a_health_or_shopping_request(self):
        experts = Specialists.__new__(Specialists)
        experts.heads = {topic: Mock() for topic in TOPICS}
        experts.heads["safety"].predict.return_value = None
        experts.heads["pantry"].predict.return_value = "shopping"
        q = "How can I count my portion of vegetable stew?"
        self.assertEqual(experts.choose(q, None, {"pantry"}), "batch")
        self.assertEqual(experts.choose(q + " Check my shopping list.", None, {"pantry"}), "shopping")
        self.assertIsNone(experts.choose(q, None, {"health", "nutrition"}))
        experts.heads["safety"].predict.return_value = "storage"
        self.assertEqual(experts.choose(q, None, {"nutrition"}), "storage")
