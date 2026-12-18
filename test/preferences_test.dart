import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/models/user_preferences.dart';
import 'package:pantry_ai/core/services/recipes/recipe_diet.dart';

void main() {
  test('split old lists and apply each exclusion independently', () {
    final prefs = UserPreferences.fromJson({
      'excluded_ingredients': [
        ' Almonds, peanut butter ',
        'almonds',
        '',
        'Soy، apples',
      ],
    });
    expect(prefs.excludedIngredients, [
      'Almonds',
      'peanut butter',
      'Soy',
      'apples',
    ]);
    for (final ingredient in ['almonds', 'PEANUT BUTTER', 'soy', 'apples']) {
      expect(
        RecipeDiet.allows(
          'Rice with $ingredient',
          diet: prefs.diet,
          exclude: prefs.excludedIngredients,
        ),
        isFalse,
      );
    }
    expect(
      UserPreferences.fromJson(prefs.toJson()).excludedIngredients,
      prefs.excludedIngredients,
    );
  });
  test('pasted exclusions keep order, spelling and multiword ingredients', () {
    expect(
      UserPreferences.exclusions([
        'Red peppers',
        ';\nsugar snap peas,red peppers,   ,MINT;',
      ]),
      ['Red peppers', 'sugar snap peas', 'MINT'],
    );
  });
}
