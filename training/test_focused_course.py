import unittest

from focused_course import select


class FocusTests(unittest.TestCase):
    def test_preserves_original_dialogues_and_card_contrasts(self):
        sample = [dict(source='cookbook', topic='ingredients'), dict(topic='safety'),
                  dict(source='recipe', topic='card_choice'), dict(source='history', topic='recall'),
                  dict(source='encyclopedia', topic='definition'), dict(source='cooking', topic='discussion')]
        kept, excluded = select(sample)
        self.assertEqual(kept, sample[1:4])
        self.assertEqual(excluded, dict(cookbook=1, encyclopedia=1, cooking=1))
        self.assertEqual(len(sample), 6)

    def test_unknown_sources_and_mislabeled_rows_stop_the_build(self):
        for row in [dict(topic='definition'), dict(source='cookbook', topic='recall'),
                    dict(source='recipe', topic='card_other'), dict(source='new', topic='safety')]:
            with self.assertRaisesRegex(ValueError, 'Unclassified'):
                select([row])
