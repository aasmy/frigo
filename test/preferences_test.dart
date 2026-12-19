import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/models/user_preferences.dart';
import 'package:pantry_ai/core/services/ai/ai_service.dart';
import 'package:pantry_ai/core/services/ai/mock_ai_service.dart';
import 'package:pantry_ai/core/services/recipes/recipe_diet.dart';

void main() {
  test('exclusions match known ingredients in all three languages', () {
    for (final (name, dish) in [
      ('حَلِيب', 'Milk and oats'),
      ('huevos', 'Boiled egg salad'),
      ('Chicken', 'أرز مع صدور الدجاج'),
      ('maní', 'Peanut butter'),
      ('mushrooms', 'Sopa de champiñones'),
      ('queso', 'طماطم مع الجبنة'),
      ('زيتون', 'Pasta con aceitunas'),
      ('فطر', 'Mushroom pasta'),
      ('sesamo', 'Sesame oil'),
      ('tomate', 'Tomatoes'),
    ]) {
      expect(
        RecipeDiet.allows(dish, diet: DietPreference.none, exclude: [name]),
        isFalse,
        reason: name,
      );
    }
    expect(
      RecipeDiet.allows('Salmon', diet: DietPreference.none, exclude: ['sal']),
      isTrue,
    );
  });
  test('exclusions apply before ranking local recipes', () {
    const inventory = [
      RecipeRequestItem(name: 'معكرونة', quantity: 1, unit: 'kg'),
    ];
    final matches = MockAiService.localRecipes(
      inventory: inventory,
      excludedIngredients: ['queso'],
    );
    expect(matches.single.id, 'local-tomato-spinach-pasta');
    expect(
      MockAiService.localRecipes(
        inventory: inventory,
        excludedIngredients: ['جبن', 'طماطم'],
      ),
      isEmpty,
    );
  });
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
