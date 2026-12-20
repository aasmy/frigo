import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/services/nutrition.dart';
import 'package:pantry_ai/features/assistant/portion_answer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'edible parts and sizes identify food without inferring a weight',
    () async {
      final data = await Nutrition.load();
      for (final (question, id) in [
        ('What is the calorie count of one fresh plum?', 169949),
        ('Calories in a small mango without the pit or skin?', 169910),
        ('How much fat is in the flesh from half an avocado?', 171705),
        ('Protein in the flesh of a mango?', 169910),
        ('Carbs in a medium cucumber with its skin?', 168409),
        ('How much protein in a small unpeeled cucumber?', 168409),
      ]) {
        expect(
          PortionQuestion.parse(question, null, 'en'),
          isNull,
          reason: question,
        );
        final request = PortionQuestion.unweighedRequest(question, 'en')!;
        expect(data.lookup(request.food)?.id, id, reason: question);
        expect(request.prompt, isNot(matches(RegExp(r'[0-9]'))));
        expect(
          request.complete('83 g')?.answer(data),
          contains('USDA FDC $id'),
        );
      }
      for (final food in [
        'mango with skin',
        'peeled mango',
        'mango without the pit',
        'mango juice',
        'mango flesh with yogurt',
        'pickled cucumber',
        'peeled cucumber',
        'cucumber without skin',
        'plum jam',
      ]) {
        expect(data.lookup(food), isNull, reason: food);
        final q = PortionQuestion.parse(
          'Calories in 105 g of $food',
          null,
          'en',
        );
        expect(q?.answer(data), isNull, reason: food);
      }
    },
  );

  test('English nutrient wording never supplies the edible weight', () async {
    final data = await Nutrition.load();
    for (final (q, field, id) in [
      (
        'How many grams of protein are in 125 g raw spinach?',
        Nutrient.protein,
        168462,
      ),
      ('How much fat in 125g avocado flesh?', Nutrient.fat, 171705),
      (
        'Can you give me the calorie content of 125g apple?',
        Nutrient.energy,
        171688,
      ),
      (
        'How many cals is a peeled raw apple weighing 125g?',
        Nutrient.energy,
        171689,
      ),
      ('What’s the carb content in 125 g of broccoli?', Nutrient.carbs, 170379),
      (
        'Calories in a 125 gram serving of pear with skin on?',
        Nutrient.energy,
        169118,
      ),
      (
        'Protein in a 125g portion of raw broccoli florets?',
        Nutrient.protein,
        169330,
      ),
      (
        'I had 125g raw spinach for lunch. What’s the fat content?',
        Nutrient.fat,
        168462,
      ),
    ]) {
      final portion = PortionQuestion.parse(q, null, 'en')!;
      expect(portion.grams, 125, reason: q);
      expect(portion.nutrients.single, field, reason: q);
      expect(portion.answer(data), contains('USDA FDC $id'), reason: q);
      final other = PortionQuestion.parse(
        'And carbs for the same portion?',
        portion,
        'en',
      )!;
      expect(other.food, portion.food);
      expect(other.grams, 125);
      expect(other.nutrients.single, Nutrient.carbs);
    }
    for (final q in [
      'How many grams of fat in avocado flesh?',
      'How many cals are in a handful of blueberries?',
      'Please show me the calorie count of an apple.',
      'I had half an avocado for dinner. What is the protein content?',
      'How many calories are in a banana after peeling it?',
    ]) {
      expect(PortionQuestion.parse(q, null, 'en'), isNull);
      final request = PortionQuestion.unweighedRequest(q, 'en')!;
      expect(data.lookup(request.food)?.raw, isTrue, reason: q);
      expect(request.prompt, isNot(matches(RegExp(r'[0-9]'))));
    }
  });

  test(
    'a nutrient phrase cannot turn a dish or two portions into one raw food',
    () async {
      final data = await Nutrition.load();
      for (final q in [
        'How many grams of protein are in 120g of cooked spinach?',
        'Give me the fat content of 200g avocado flesh with oil.',
        'What’s the carb count for 120g apple and 80g pear?',
        'Calories in a peeled raw apple pie weighing 90g?',
        'How many cals in a handful of 90g grapes and milk?',
        'Calories in a 125 g serving of peeled pear?',
        'Carbs in a 120 gram portion of pear with syrup?',
        'Protein in a serving of 92g cooked spinach?',
        'I had a 150g serving of banana bread. What’s the fat content?',
      ]) {
        expect(
          PortionQuestion.parse(q, null, 'en')?.answer(data),
          isNull,
          reason: q,
        );
      }
    },
  );

  test(
    'raw food lookups preserve source, nutrient and quantity across languages',
    () async {
      final data = await Nutrition.load();
      // Source ID, localized ingredient, energy, protein, carbohydrate, fat, fiber and sodium (mg) per 100 g.
      const references = [
        (
          168389,
          ['asparagus', 'الهليون', 'espárragos'],
          [20, 2.2, 3.88, .12, 2.1, 2],
        ),
        (168448, ['pumpkin', 'يقطين', 'pumpkin'], [26, 1, 6.5, .1, .5, 1]),
        (
          169134,
          ['pomegranate', 'رمان', 'granada'],
          [83, 1.67, 18.7, 1.17, 4, 3],
        ),
        (
          169231,
          ['ginger root', 'جذر الزنجبيل', 'raíz de jengibre'],
          [80, 1.82, 17.77, .75, 2, 13],
        ),
        (169260, ['okra', 'بامية', 'quimbombó'], [33, 1.93, 7.45, .19, 3.2, 7]),
        (169949, ['plum', 'برقوق', 'ciruelas'], [46, .7, 11.42, .28, 1.4, 0]),
        (
          170068,
          ['watercress', 'جرجير الماء', 'berros'],
          [11, 2.3, 1.29, .1, .5, 41],
        ),
        (170465, ['turnips', 'لفت', 'nabo'], [28, .9, 6.43, .1, 1.8, 67]),
        (
          171697,
          ['apricot', 'مشمش', 'albaricoque'],
          [48, 1.4, 11.12, .39, 2, 1],
        ),
        (
          171711,
          ['blueberries', 'توت أزرق', 'arándanos azules'],
          [57, .74, 14.49, .33, 2.4, 1],
        ),
        (173021, ['figs', 'تين', 'higo'], [74, .75, 19.18, .3, 2.9, 1]),
        (169910, ['mango', 'مانغا', 'mango'], [60, .82, 14.98, .38, 1.6, 1]),
        (
          169387,
          ['arugula', 'جرجير', 'rúcula'],
          [25, 2.58, 3.65, .66, 1.6, 27],
        ),
        (
          170427,
          ['green bell pepper', 'فليفلة خضرا', 'pimiento verde dulce'],
          [20, .86, 4.64, .17, 1.7, 3],
        ),
        (
          173946,
          ['blackberry', 'توت العليق الأسود', 'zarzamora'],
          [43, 1.39, 9.61, .49, 5.3, 1],
        ),
        (
          168421,
          ['kale', 'كرنب أجعد', 'col rizada'],
          [35, 2.92, 4.42, 1.49, 4.1, 53],
        ),
      ];
      const forms = [
        (
          'en',
          ['Calories', 'Protein', 'Carbs', 'Fat', 'Fiber', 'Sodium'],
          'in',
          ['100 g', '0.1 kg', '280g'],
        ),
        (
          'ar',
          ['سعرات', 'بروتين', 'كربوهيدرات', 'دهون', 'ألياف', 'صوديوم'],
          'في',
          ['١٠٠ غ', '٠٫١ كغ', '٢٨٠غ'],
        ),
        (
          'es',
          [
            'Calorías',
            'Proteínas',
            'Carbohidratos',
            'Grasas',
            'Fibra',
            'Sodio',
          ],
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
      expect(checked, 864);
    },
  );

  test('purslane has measured protein and no reported fiber', () async {
    final data = await Nutrition.load();
    for (final (language, protein, fiber) in [
      ('ar', 'بروتين في ١٠٠ غ بقلة', 'ألياف في ١٠٠ غ الرجلة'),
      ('en', 'Protein in 100 g purslane', 'Fiber in 100 g purslane'),
      ('es', 'Proteínas en 100 g verdolaga', 'Fibra en 100 g verdolaga'),
    ]) {
      final supplied = PortionQuestion.parse(protein, null, language)!;
      final hidden = PortionQuestion.parse(fiber, null, language)!;
      expect(supplied.answer(data), contains('≈ 2.03 '));
      expect(supplied.answer(data), contains('USDA FDC 169274'));
      expect(hidden.answer(data), isNull);
      expect(hidden.missingFiber(data), isTrue);
    }
  });

  test(
    'juice, preparations and different produce never inherit a raw match',
    () async {
      final data = await Nutrition.load();
      for (final (name, id) in [
        ('خوخ', 169949),
        ('جرجير', 170068),
        ('تين مجفف', 173021),
        ('عصير رمان', 169134),
        ('ground ginger', 169231),
        ('ciruela pasa', 169949),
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
