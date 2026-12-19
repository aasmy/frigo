import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/services/nutrition.dart';
import 'package:pantry_ai/features/assistant/portion_answer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'raw food lookups preserve source, nutrient and quantity across languages',
    () async {
      final data = await Nutrition.load();
      // Source ID, localized ingredient, energy, protein, carbohydrate, fat, fiber per 100 g.
      const references = [
        (169910, ['mango', 'مانغا', 'mango'], [60, .82, 14.98, .38, 1.6]),
        (169387, ['arugula', 'جرجير', 'rúcula'], [25, 2.58, 3.65, .66, 1.6]),
        (
          170427,
          ['green bell pepper', 'فليفلة خضرا', 'pimiento verde dulce'],
          [20, .86, 4.64, .17, 1.7],
        ),
        (
          173946,
          ['blackberry', 'توت العليق الأسود', 'zarzamora'],
          [43, 1.39, 9.61, .49, 5.3],
        ),
        (
          168421,
          ['kale', 'كرنب أجعد', 'col rizada'],
          [35, 2.92, 4.42, 1.49, 4.1],
        ),
      ];
      const forms = [
        (
          'en',
          ['Calories', 'Protein', 'Carbs', 'Fat', 'Fiber'],
          'in',
          ['100 g', '0.1 kg', '280g'],
        ),
        (
          'ar',
          ['سعرات', 'بروتين', 'كربوهيدرات', 'دهون', 'ألياف'],
          'في',
          ['١٠٠ غ', '٠٫١ كغ', '٢٨٠غ'],
        ),
        (
          'es',
          ['Calorías', 'Proteínas', 'Carbohidratos', 'Grasas', 'Fibra'],
          'en',
          ['100 g', '0,1 kg', '280g'],
        ),
      ];
      var checked = 0;
      for (final (fdc, names, values) in references) {
        for (final (language, form) in forms.indexed) {
          final (code, fields, link, amounts) = form;
          for (final (field, label) in fields.indexed) {
            for (final (weight, amount) in amounts.indexed) {
              final input = '$label $link $amount ${names[language]}';
              final portion = PortionQuestion.parse(input, null, code)!;
              expect(portion.language, code, reason: input);
              expect(
                portion.nutrients.single,
                Nutrient.values[field],
                reason: input,
              );
              expect(portion.grams, weight == 2 ? 280 : 100);
              final reply = portion.answer(data);
              expect(reply, isNotNull, reason: input);
              expect(reply, contains('USDA FDC $fdc'), reason: input);
              final value = RegExp(r'≈ ([0-9.]+) ').firstMatch(reply!)![1]!;
              expect(
                double.parse(value),
                closeTo(values[field] * (weight == 2 ? 2.8 : 1), .00501),
                reason: input,
              );
              checked++;
            }
          }
        }
      }
      expect(checked, 225);
    },
  );

  test(
    'juice, preparations and different produce never inherit a raw match',
    () async {
      final data = await Nutrition.load();
      for (final (name, id) in [
        ('mango juice', 169910),
        ('عصير مانجو', 169910),
        ('rúcula cocida', 169387),
        ('pepper', 170427),
        ('فلفل حار', 170427),
        ('black mulberry', 173946),
        ('توت أسود', 173946),
        ('mermelada de zarzamora', 173946),
      ]) {
        expect(data.lookup(name)?.id, isNot(id), reason: name);
      }
    },
  );
}
