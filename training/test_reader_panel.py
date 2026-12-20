import unittest

from reader_panel import panel, rewrite


class WordingPanelTests(unittest.TestCase):
    def setUp(self):
        self.rows = ([('How much fat is listed for A?', 0, []), ('قديش في دهون بالخيار أ؟', 1, [])],
                     ['5 g FDC 111111', '5 غ FDC 111111'], [0, 0])
        self.rule = dict(name='one', action='read', en='{tag} {name}', ar='{name} {tag}')

    def test_supported_preserves_the_original_field(self):
        en, ar = panel([self.rule], self.rows)
        self.assertEqual((en['question'], ar['question']), ('A fat', 'دهون أ'))
        self.assertEqual((en['target'], ar['target']), (0, 0))

    def test_unsupported_changes_target_to_abstention(self):
        rule = dict(self.rule, action='decline', ar='{name} و{second}', en='{tag} and {other}')
        en, ar = panel([rule], self.rows)
        self.assertEqual((en['question'], ar['question']), ('A and B', 'دهون وبروتين'))
        self.assertEqual((en['target'], ar['target']), (4, 4))
        self.assertEqual(ar['answer'], 'غير مذكور')

    def test_duplicate_or_incomplete_rule_fails(self):
        for rules in ([self.rule]*2, [dict(self.rule, ar='{name}')],
                      [self.rule, dict(self.rule, name='different')]):
            with self.assertRaises(ValueError):
                panel(rules, self.rows)
        with self.assertRaises(ValueError):
            rewrite('{name}', 'A or B fat?', 0)
