import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/services/images/ingredient_catalog.dart';
import 'package:pantry_ai/core/services/nutrition.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'raw parts use their own records and missing fiber stays unknown',
    () async {
      final nutrition = await Nutrition.load();
      for (final (label, expected) in [
        ('Raw broccoli florets', [169330, 28, 2.98, 5.06, 0.35, 2.3, 27]),
        ('Broccoli stem', [169331, 28, 2.98, 5.24, 0.35, null, 27]),
        ('Peeled apple', [171689, 48, 0.27, 12.76, 0.13, 1.3, 0]),
        ('Apple with the skin', [171688, 52, 0.26, 13.81, 0.17, 2.4, 1]),
      ]) {
        final facts = nutrition.lookup(label)!;
        expect(
          [
            facts.id,
            facts.energy,
            facts.protein,
            facts.carbs,
            facts.fat,
            facts.fiber,
            facts.sodiumMg,
          ],
          expected,
          reason: label,
        );
      }
      for (final food in [
        'steamed broccoli stems',
        'fried broccoli florets',
        'apple with skin and sugar',
        'peeled apple pie',
        'boiled peeled apple',
      ]) {
        expect(nutrition.lookup(food), isNull, reason: food);
      }
    },
  );
  test('translation keeps the exact food for data and photos', () async {
    final nutrition = await Nutrition.load();
    final catalog = IngredientCatalog.instance;
    await catalog.load();
    for (final name in ['Spinach', 'espinacas', 'سَبَانِخ']) {
      expect(catalog.match(name), 'Spinach');
      final facts = nutrition.lookup(name)!;
      expect(facts.id, 168462);
      expect(facts.raw, isTrue);
      expect(
        [facts.energy, facts.protein, facts.carbs, facts.fat],
        [23, 2.86, 3.63, .39],
      );
    }
    expect(catalog.match('Radishes'), 'Radish');
    expect(catalog.match('queso cheddar'), 'Cheddar Cheese');
    expect(catalog.match('صدر دجاج'), 'Chicken Breast');
    expect(catalog.match('aceite de oliva'), 'Olive Oil');
    expect(nutrition.lookup('Chicken Breast')?.energy, 120);
    expect(nutrition.lookup('olive oil')?.raw, isFalse);
  });

  test(
    'ambiguous products and other preparations do not inherit generic values',
    () async {
      final nutrition = await Nutrition.load();
      for (final label in [
        'chicken',
        'fried chicken breast',
        'milk',
        'apple pie',
        'spinach dip',
        'spinach soup',
        'tomato ketchup',
        'canned tomatoes',
        'cooked eggs',
        '',
      ]) {
        expect(nutrition.lookup(label), isNull, reason: label);
      }
    },
  );
}
