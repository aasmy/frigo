import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/services/images/ingredient_catalog.dart';
import 'package:pantry_ai/core/services/nutrition.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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
