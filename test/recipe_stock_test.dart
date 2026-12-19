import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pantry_ai/core/services/ai/ai_service.dart';
import 'package:pantry_ai/core/services/ai/llm_ai_service.dart';
import 'package:pantry_ai/core/services/ai/llm_client.dart';
import 'package:pantry_ai/core/services/ai/mock_ai_service.dart';
import 'package:pantry_ai/core/services/ai/proxy_client.dart';
import 'package:pantry_ai/core/services/frigo_api.dart';
import 'package:pantry_ai/core/services/recipes/recipe_api_service.dart';

void main() {
  test('a hosted recipe cannot mark missing food as available', () async {
    final api = FrigoApi(
      Uri.parse('https://api.example.org'),
      '705656e8-81f4-44d0-8f41-787b11f4f7aa',
      MockClient(
        (_) async => http.Response(
          jsonEncode({
            'text': jsonEncode({
              'recipes': [
                {
                  'title': 'Breakfast',
                  'ingredients': [
                    {'name': 'Eggs', 'have': true, 'use_soon': true},
                    {'name': 'Rice', 'have': true, 'use_soon': true},
                    {'name': 'Milk', 'have': false},
                  ],
                },
              ],
            }),
          }),
          200,
        ),
      ),
    );
    final service = LlmAiService(
      client: ProxyClient(api, AiProvider.huggingFace),
      fallback: MockAiService(latency: Duration.zero),
    );
    final recipe = (await service.generateRecipes(
      inventory: const [
        RecipeRequestItem(name: 'Eggplant', quantity: 1, unit: 'piece'),
        RecipeRequestItem(
          name: 'أرز',
          quantity: 1,
          unit: 'kg',
          expiresInDays: 10,
        ),
        RecipeRequestItem(
          name: 'Leche',
          quantity: 1,
          unit: 'L',
          expiresInDays: 1,
        ),
      ],
    )).single;
    expect(recipe.title, 'Breakfast');
    expect(recipe.missingIngredients.single.name, 'Eggs');
    expect(recipe.useSoonIngredients.single.name, 'Milk');
    expect(recipe.availableIngredients.map((i) => i.name), ['Rice', 'Milk']);
  });

  test(
    'cached recipes refresh stock and urgency after groceries change',
    () async {
      var lookups = 0;
      final queries = <String>[];
      final service = RecipeApiService(
        MockClient((request) async {
          if (request.url.path.endsWith('filter.php')) {
            queries.add(request.url.queryParameters['i']!);
            return http.Response('{"meals":[{"idMeal":"7"}]}', 200);
          }
          lookups++;
          return http.Response(
            '{"meals":[{"strMeal":"Bowl","strIngredient1":"Spinach","strIngredient2":"Rice","strInstructions":"Cook rice."}]}',
            200,
          );
        }),
      );
      final first = (await service.discoverByInventory(
        inventoryNames: ['سبانخ'],
        prioritise: ['سبانخ'],
      )).single;
      expect(first.useSoonIngredients.single.name, 'Spinach');
      expect(first.missingIngredients.single.name, 'Rice');
      final second = (await service.discoverByInventory(
        inventoryNames: ['Arroz'],
      )).single;
      expect(second.useSoonIngredients, isEmpty);
      expect(second.availableIngredients.single.name, 'Rice');
      expect(second.missingIngredients.single.name, 'Spinach');
      expect(queries, ['spinach', 'rice']);
      expect(lookups, 1);
    },
  );
}
