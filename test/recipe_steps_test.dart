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
