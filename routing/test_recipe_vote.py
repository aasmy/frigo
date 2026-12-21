from pathlib import Path
import tempfile
import unittest

from routing.recipe_vote import RecipeVote, eligible, examples, features


class RecipeVoteTest(unittest.TestCase):
    def setUp(self):
        self.data = []
        for i, start in enumerate(["show", "teach", "explain", "outline"]):
            self.data.extend([
                ((start, "how", "to", "make", "@dish"), True, i),
                ((start, "how", "to", "make", "@dish", "with", "@product"), True, i),
                ((start, "how", "to", "store", "@dish"), False, i),
                ((start, "how", "to", "make", "@dish", "safe"), False, i),
            ])

    def test_positional_terms_and_order(self):
        self.assertIn("< make", features(("make", "@dish")))
        self.assertIn("> make", features(("@dish", "make")))
        self.assertRaises(ValueError, features, ("make", "it"))

    def test_whole_products_and_negative_requests(self):
        words = set("show how to make with no never sesame oil".split())
        self.assertTrue(eligible(("make", "@dish", "with", "@product"), words))
        for phrase in ("never make @dish", "show @dish", "order @dish",
                       "make @dish @dish", "make @dish with @product @product",
                       "make @dish with sesame @product", "make @dish unsafe"):
            self.assertFalse(eligible(phrase.split(), words))

    def test_no_leakage_or_bad_teacher_alignment(self):
        self.assertEqual(len(examples(self.data * 2)), len(self.data))
        tokens = self.data[0][0]
        for pair in [(True, 1), (False, 0)]:
            self.assertRaises(ValueError, examples, self.data + [(tokens, *pair)])
        self.assertRaises(ValueError, RecipeVote.fit, self.data, {})
        bad = {k: 2.0 for k, _, _ in self.data}
        self.assertRaises(ValueError, RecipeVote.fit, self.data, bad)
        self.assertRaises(ValueError, RecipeVote, ["make"], {"make": 128}, 1, 0.8)

    def test_integer_scores_round_trip_and_threshold(self):
        for teacher in (None, {k: float(y) for k, y, _ in self.data}):
            fit, held = RecipeVote.fit(self.data, teacher)
            self.assertEqual(len(held), len(self.data))
            self.assertTrue(fit.accepts(("show", "how", "to", "make", "@dish")))
            self.assertFalse(fit.accepts(("teach", "how", "to", "store", "@dish")))
            with tempfile.TemporaryDirectory() as tmp:
                path = Path(tmp) / "model.json"
                fit.save(path)
                copy = RecipeVote.load(path)
                self.assertRaises(FileExistsError, fit.save, path)
                for tokens, label, _ in self.data:
                    self.assertEqual(fit.score(tokens), copy.score(tokens))
                    if not label:
                        score, ok = held[tokens]
                        self.assertFalse(ok and score > fit.threshold)
        tie = RecipeVote(["make"], {"make": 1}, 2, 0.8)
        tokens = ("make", "@dish")
        tie.threshold = tie.score(tokens)
        self.assertFalse(tie.accepts(tokens))
