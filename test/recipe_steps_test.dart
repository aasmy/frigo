import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pantry_ai/core/services/recipes/recipe_api_service.dart';
import 'package:pantry_ai/core/services/recipes/recipe_steps.dart';

void main() {
  test(
    'numbered recipes keep the full final instructions from the library',
    () async {
      final instructions = [
        'STEP 1',
        '1.5 cups of water go into the pot.',
        for (var i = 2; i <= 11; i++) '$i) Stir for $i seconds.',
        'Step 12: Serve warm.',
      ].join('\r\n');
      final service = RecipeApiService(
        MockClient(
          (_) async => http.Response(
            jsonEncode({
              'meals': [
                {
                  'strMeal': 'Soup',
                  'strIngredient1': 'Carrots',
                  'strInstructions': instructions,
                },
              ],
            }),
            200,
          ),
        ),
      );
      final meal = (await service.random(count: 1)).single;
      expect(meal.steps, hasLength(12));
      expect(meal.steps.first, '1.5 cups of water go into the pot.');
      expect(meal.steps.last, 'Serve warm.');
    },
  );

  test('fractional hours keep their whole quantity and unit', () {
    for (final (directions, minutes) in [
      ('Simmer for 1/2 hour.', 30),
      ('Bake for 1.5 hours.', 90),
      ('Bake for 1,5 hrs.', 90),
      ('Roast for 1 1/2 hours.', 90),
      ('Chill for 1½ hours.', 90),
      ('Steam for ¼ hour. Rest 5 min.', 20),
      ('Stir for 2½ minutes.', 3),
      ('After 1 hour 15 minutes, serve.', 75),
      ('Allow 10–15 minutes.', 15),
    ]) {
      expect(instructionMinutes(directions), minutes, reason: directions);
    }
    expect(instructionMinutes('Mix 1/2 cup with 2 eggs.'), isNull);
    expect(instructionMinutes('Bake for 1/0 hour.'), isNull);
  });

  test('a single paragraph keeps short steps and decimal ingredients', () {
    expect(parseRecipeInstructions('1. Mix 1.5 cups. 2. Fry. 3. Eat!'), [
      'Mix 1.5 cups.',
      'Fry.',
      'Eat!',
    ]);
    expect(parseRecipeInstructions('  \n \n'), isEmpty);
  });

  test('saved instructions lose labels but keep quantities and timers', () {
    expect(
      recipeSteps([
        'Paso 1: Mezcla.',
        'الخطوة ٢: قلّب.',
        ' 3. Serve on a warm plate.',
        '4)Stir.',
        '1:2 ratio',
        '1.25 kg',
        '2 eggs',
        '200°C',
        '١:٣٠ دقيقة',
      ]),
      [
        'Mezcla.',
        'قلّب.',
        'Serve on a warm plate.',
        'Stir.',
        '1:2 ratio',
        '1.25 kg',
        '2 eggs',
        '200°C',
        '١:٣٠ دقيقة',
      ],
    );
  });
}
