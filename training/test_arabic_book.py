import unittest
import xml.etree.ElementTree as ET

from arabic_book import extract, ingredients


class ArabicBookTests(unittest.TestCase):
    text = '== المكونات ==\n* [[أرز]]\n* عدس\n* ملح (اختياري)\n== الطريقة ==\n* طبق جانبي'

    def test_only_ingredient_lines(self):
        self.assertEqual(ingredients(self.text), ['أرز', 'عدس', 'ملح (اختياري)'])
        for text in [self.text+'\n'+self.text, self.text+'http://example.org', self.text.replace('أرز', 'أرز|رز'),
                     self.text.replace('عدس', '[[ملف:صورة]]'), self.text.replace('* عدس', 'عدس')]:
            self.assertIsNone(ingredients(text))

    def test_revisions_and_attribution(self):
        template = '<page><title>كتاب الطبخ/عدس</title><ns>0</ns><id>42</id><revision>' \
                   '<id>52</id><text>'+self.text+'</text></revision></page>'
        tree = ET.fromstring('<root xmlns="urn:test">'+template+'</root>')
        rows, counts = extract(tree, {52})
        self.assertEqual(counts['lines'], 3)
        self.assertTrue(rows[0]['source'].endswith('oldid=52'))
        self.assertIn('curid=42', rows[0]['history'])
        self.assertEqual(extract(tree, set())[0], [])
        with self.assertRaisesRegex(ValueError, 'missing'):
            extract(tree, {50})
        with self.assertRaisesRegex(ValueError, 'Repeated'):
            extract(ET.fromstring('<root>'+template*2+'</root>'), {52})
