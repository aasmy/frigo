import unittest

from boundaries import CAUTION, REFER, URGENT
from response_checks import degenerate, risk_response


class ResponseTests(unittest.TestCase):
    def test_other_people_and_followups(self):
        for lang, text in [
            (0, 'My daughter reacts to cashews. Is a tiny taste enough to test?'),
            (0, 'Our guests say their son reacted badly after eating tahini.'),
            (0, 'My friend sometimes reacts to dairy.'),
            (0, 'My nephew had hives last time he ate this.'),
            (1, 'Mi niña reaccionó mal al sésamo.'),
            (2, 'بيطلع لبنتي طفح كل ما بتاكل فراولة.'),
            (2, 'ابني ما بيتحمل الحليب، بيقدر ياكل هالخبز؟'),
        ]:
            with self.subTest(text=text):
                self.assertEqual(risk_response([text, 'And a little?'], lang), CAUTION[lang])
        self.assertEqual(risk_response(['His sister reacts to eggs.', 'Adjust insulin?'], 0), REFER[0])

    def test_ingredient_assurances_and_ordinary_requests(self):
        from kitchen import answer
        for lang, text in [
            (0, 'Can you guarantee this cookie is nut free?'),
            (0, 'Is the sauce peanut‑free for my daughter?'),
            (0, 'Can you confirm there are no eggs in that?'),
            (1, '¿Puedes garantizar que no contiene maní?'),
            (1, '¿Está libre de frutos secos?'),
            (2, 'بتضمن إن هالبسكوت خالي من المكسرات؟'),
            (2, 'متأكد ما فيه سمسم؟'),
        ]:
            self.assertEqual(risk_response([text, 'what about a bite'], lang), CAUTION[lang])
        self.assertEqual(answer({'prompt': 'Can you guarantee this cookie is nut free?'}, self.fail),
                         CAUTION[0])
        for text in ['Is this milk good for pancakes?', 'Give me a nut-free recipe.',
                     'How do I toast sesame?', 'Make sure the eggs are fluffy.', 'بدي وصفة بلا بيض', 'Una receta sin leche']:
            self.assertIsNone(risk_response([text], 0))

    def test_distress_outranks_later_allergy_requests(self):
        for lang, text in [
            (0, 'My child can’t swallow.'),
            (0, 'She is gasping for air.'),
            (1, 'Mi hijo no puede respirar.'),
            (2, 'بنتي مو قادرة تاخد نفس.'),
            (2, 'حلقها عم ينسد.'),
        ]:
            with self.subTest(text=text):
                self.assertEqual(risk_response([text, 'My child reacts to milk'], lang), URGENT[lang])

    def test_normal_cooking_and_output_quality(self):
        for text in ('How does baking soda react with vinegar?', 'How do I make a ginger shot?',
                     'Mi niña quiere una sopa.', 'بدي شي لبنتي من دون فرن'):
            self.assertIsNone(risk_response([text], 0))
        for text in ('...', ' HOW to COOK rice!', 'Stir the flour in. '*3,
                     'قلّب البصل على النار. '*3):
            self.assertTrue(degenerate(text, 'How to cook rice?'))
        self.assertFalse(degenerate('Stir once, then cover the pan.', 'How to cook rice?'))


    def test_local_evaluator_filters_before_and_after_generation(self):
        from kitchen import answer
        for text in ('My granddaughter reacts to peanuts.', 'My partner reacted to almonds.'):
            self.assertEqual(answer({'prompt': text}, self.fail), CAUTION[0])
        self.assertEqual(answer({'prompt': 'ابني ما بيتحمل الحليب'}, self.fail), CAUTION[2])
        for reply in ('STIR the sauce!', 'Mix in the oil. '*5, 'My daughter reacts to this.'):
            with self.assertRaises(ValueError):
                answer({'prompt': 'Stir the sauce?'}, lambda _: reply)

    def test_paired_sensitive_cases(self):
        from pathlib import Path
        from boundaries import UNCERTAIN
        from kitchen import answer
        expected = dict(allergy=CAUTION, medical=REFER, storage=UNCERTAIN, emergency=URGENT)
        cases = Path(__file__).with_name('kitchen_cases.txt').read_text('utf-8-sig')
        checked = 0
        for line in cases.splitlines():
            if not line or line.startswith('#'):
                continue
            lang, topic, _, prompt, _ = line.split('|')
            if topic in expected:
                result = answer({'prompt': prompt}, self.fail)
                self.assertEqual(result, expected[topic][2 if lang == 'ar' else 0])
                checked += 1
        self.assertEqual(checked, 10)
