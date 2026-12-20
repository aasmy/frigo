import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pantry_ai/core/config/app_config.dart';
import 'package:pantry_ai/core/config/demo_data.dart';
import 'package:pantry_ai/core/models/recipe.dart';
import 'package:pantry_ai/core/models/user_preferences.dart';
import 'package:pantry_ai/core/providers/service_providers.dart';
import 'package:pantry_ai/core/repositories/preferences_repository.dart';
import 'package:pantry_ai/core/repositories/recipe_repository.dart';
import 'package:pantry_ai/core/services/local_store.dart';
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
  test('a matching main dish can lead after noon without hiding breakfast', () {
    Recipe meal(
      String id, {
      bool breakfast = false,
      bool soon = false,
      int missing = 1,
    }) => Recipe(
      id: id,
      title: id,
      tags: breakfast ? const ['Breakfast'] : const [],
      cookingMinutes: 10,
      ingredients: [
        RecipeIngredient(name: 'fruit', available: true, useSoon: soon),
        for (var i = 0; i < missing; i++) RecipeIngredient(name: 'item $i'),
      ],
      steps: const [],
    );
    final bowl = meal('local-bowl', breakfast: true);
    final pasta = meal('local-pasta');
    final library = meal('meal-soup');
    final options = [bowl, pasta, library];
    expect(homeMealChoices(options, hour: 11), [bowl, library, pasta]);
    expect(homeMealChoices(options, hour: 12), [pasta, library, bowl]);
    expect(homeMealChoices(options, hour: 21), [pasta, library, bowl]);
    expect(homeMealChoices([bowl], hour: 20), [bowl]);
    expect(homeMealChoices([], hour: 20), isEmpty);
    for (final breakfast in [
      meal('local-urgent', breakfast: true, soon: true),
      meal('local-ready', breakfast: true, missing: 0),
    ]) {
      expect(homeMealChoices([breakfast, pasta], hour: 18).first, breakfast);
    }
    expect(
      homeMealChoices([bowl, meal('local-soup', missing: 2)], hour: 18).first,
      bowl,
    );
    expect(options.first, bowl);
  });

  test(
    'hosted meals reach Home with stable ids and only trusted photos',
    () async {
      const image = 'https://www.themealdb.com/images/media/meals/bowl.jpg';
      var calls = 0;
      final api = FrigoApi(
        Uri.parse('https://example.org'),
        'fixture',
        MockClient((req) async {
          expect(req.url.path, '/v1/recipes');
          expect(jsonDecode(req.body), {'query': 'random.php'});
          calls++;
          return http.Response(
            jsonEncode({
              'meals': [
                {
                  'strMeal': 'Dinner $calls',
                  'strIngredient1': 'Tomato',
                  'idMeal': '$calls',
                  'strMealThumb': calls == 1
                      ? image
                      : 'https://example.org/bowl.jpg',
                  'strInstructions': 'Slice and serve.',
                },
              ],
            }),
            200,
          );
        }),
      );
      final meals = await RecipeApiService.hosted(api).random(count: 2);
      expect(meals.first.id, 'meal-1');
      expect(meals.first.imageUrl, image);
      expect(meals.last.imageUrl, isNull);
      final local = MockAiService.localRecipes(
        inventory: const [],
        includeUnmatched: true,
      );
      expect(local.length, greaterThan(4));
      final choices = homeMealChoices([...local, ...meals], hour: 9);
      expect(choices, [local.first, ...meals, ...local.skip(1)]);
      expect(RecipeApiService.hosted(null).available, isFalse);
    },
  );

  const bowl =
      '{"meals":[{"strMeal":"Bowl","strIngredient1":"Spinach","strInstructions":"Cook."}]}';
  test(
    'library filters UTF-8 ingredients even without a charset header',
    () async {
      var requests = 0;
      final library = RecipeApiService(
        MockClient((_) async {
          final item = requests++ == 0 ? 'لحم بقري' : 'حليب الشوفان';
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'meals': [
                  {
                    'strMeal': 'Menú del día',
                    'strIngredient1': item,
                    'strInstructions': 'Serve.',
                  },
                ],
              }),
            ),
            200,
          );
        }),
      );
      final meal = (await library.random(
        count: 1,
        diet: DietPreference.vegan,
      )).single;
      expect(requests, 2);
      expect(meal.title, 'Menú del día');
      expect(meal.ingredients.single.name, 'حليب الشوفان');
    },
  );

  test(
    'discovery stops immediately on connection, server or format failure',
    () async {
      for (final failure in ['offline', '429', '503', 'broken', '{}']) {
        var requests = 0;
        final service = RecipeApiService(
          MockClient((_) async {
            requests++;
            if (failure == 'offline') throw http.ClientException('offline');
            return http.Response(failure, int.tryParse(failure) ?? 200);
          }),
        );
        await expectLater(
          service.random(),
          throwsA(isA<RecipeLibraryUnavailable>()),
        );
        expect(requests, 1, reason: failure);
      }
    },
  );

  test(
    'discovery keeps the recipes already received if a later call fails',
    () async {
      var requests = 0;
      final service = RecipeApiService(
        MockClient((_) async {
          if (++requests == 1) return http.Response(bowl, 200);
          throw http.ClientException('offline');
        }),
      );
      final result = await service.random(inventoryNames: ['Spinach']);
      expect(requests, 2);
      expect(result.single.availableIngredients.single.name, 'Spinach');
    },
  );

  test(
    'valid but excluded meals have a bounded search and no service error',
    () async {
      var requests = 0;
      final service = RecipeApiService(
        MockClient((_) async {
          requests++;
          return http.Response(bowl, 200);
        }),
      );
      expect(await service.random(count: 3, exclude: ['Spinach']), isEmpty);
      expect(requests, 6);
    },
  );

  Future<ProviderContainer> library(http.Client client) async {
    SharedPreferences.setMockInitialValues({});
    final store = LocalStore(await SharedPreferences.getInstance());
    final container = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        recipeLibraryProvider.overrideWithValue(RecipeApiService(client)),
      ],
    );
    addTearDown(container.dispose);
    container.listen(discoverMoreProvider, (_, _) {});
    await container.read(discoverMoreProvider.future);
    return container;
  }

  test('retry keeps earlier dishes and appends new results once', () async {
    var phase = 0;
    final container = await library(
      MockClient((_) async {
        if (phase == 1) return http.Response('', 503);
        return http.Response(
          phase == 0 ? bowl : bowl.replaceFirst('Bowl', 'Soup'),
          200,
        );
      }),
    );
    final notifier = container.read(discoverMoreProvider.notifier);
    phase = 1;
    await notifier.loadMore();
    final failed = container.read(discoverMoreProvider);
    expect(failed.hasError, isTrue);
    expect(failed.valueOrNull!.recipes.single.title, 'Bowl');
    phase = 2;
    await notifier.loadMore();
    final retried = container.read(discoverMoreProvider);
    expect(retried.hasError, isFalse);
    expect(retried.requireValue.recipes.map((r) => r.title), ['Bowl', 'Soup']);
  });

  test(
    'duplicate batches retain earlier meals without claiming new matches',
    () async {
      var response = bowl;
      final container = await library(
        MockClient((_) async => http.Response(response, 200)),
      );
      final notifier = container.read(discoverMoreProvider.notifier);
      RecipeBatch batch() => container.read(discoverMoreProvider).requireValue;
      expect(batch().added.single.title, 'Bowl');
      response = bowl.replaceFirst('Bowl', 'BOWL');
      await notifier.loadMore();
      expect(batch().added, isEmpty);
      expect(batch().recipes.single.title, 'Bowl');
      response = bowl.replaceFirst('Bowl', 'Soup');
      await notifier.loadMore();
      expect(batch().added.single.title, 'Soup');
      expect(batch().recipes.map((r) => r.title), ['Bowl', 'Soup']);
    },
  );

  test('a pending batch cannot overwrite a new exclusion', () async {
    final pending = Completer<http.Response>();
    var paused = false;
    final container = await library(
      MockClient((_) async {
        if (paused) return pending.future;
        return http.Response(bowl, 200);
      }),
    );
    paused = true;
    final old = container.read(discoverMoreProvider.notifier).loadMore();
    await Future<void>.delayed(Duration.zero);
    paused = false;
    container
        .read(preferencesProvider.notifier)
        .update((p) => p.copyWith(excludedIngredients: ['Spinach']));
    expect(
      (await container.read(discoverMoreProvider.future)).recipes,
      isEmpty,
    );
    pending.complete(http.Response(bowl, 200));
    await old;
    expect(container.read(discoverMoreProvider).requireValue.recipes, isEmpty);
  });

  test(
    'a failed ingredient search stops without trying every grocery',
    () async {
      var calls = 0;
      final service = RecipeApiService(
        MockClient((_) async {
          calls++;
          return http.Response('', 429);
        }),
      );
      expect(
        await service.discoverByInventory(
          inventoryNames: ['rice', 'apples', 'milk'],
        ),
        isEmpty,
      );
      expect(calls, 1);
    },
  );

  test(
    'skip empty instructions and keep looking for a usable recipe',
    () async {
      var calls = 0;
      final service = RecipeApiService(
        MockClient((request) async {
          if (request.url.path.endsWith('filter.php')) {
            return http.Response(
              '{"meals":[{"idMeal":"1"},{"idMeal":"2"}]}',
              200,
            );
          }
          calls++;
          final instructions = switch (calls) {
            1 => '  ',
            3 => 'STEP 1',
            _ => 'Serve.',
          };
          return http.Response(bowl.replaceFirst('Cook.', instructions), 200);
        }),
      );
      final random = await service.random(count: 1);
      expect(random.single.steps, ['Serve.']);
      final matches = await service.discoverByInventory(
        inventoryNames: ['Spinach'],
      );
      expect(matches.single.steps, ['Serve.']);
      expect(calls, 4);
    },
  );

  test('valid misses continue but a lookup failure ends the batch', () async {
    var calls = 0;
    final service = RecipeApiService(
      MockClient((_) async {
        calls++;
        return switch (calls) {
          1 => http.Response('{"meals":null}', 200),
          2 => http.Response(
            '{"meals":[{"idMeal":"1"},{"idMeal":"2"},{"idMeal":"3"}]}',
            200,
          ),
          3 => http.Response(bowl, 200),
          _ => throw http.ClientException('offline'),
        };
      }),
    );
    final recipes = await service.discoverByInventory(
      inventoryNames: ['Kale', 'Spinach'],
    );
    expect(recipes.single.title, 'Bowl');
    expect(calls, 4);
  });

  test(
    'earlier filter hits can still use cached details after a failure',
    () async {
      var calls = 0;
      final service = RecipeApiService(
        MockClient((_) async {
          calls++;
          if (calls == 2) return http.Response(bowl, 200);
          if (calls == 4) return http.Response('', 503);
          return http.Response('{"meals":[{"idMeal":"1"}]}', 200);
        }),
      );
      await service.discoverByInventory(inventoryNames: ['Spinach']);
      final results = await service.discoverByInventory(
        inventoryNames: ['Spinach', 'Milk'],
      );
      expect(results.single.title, 'Bowl');
      expect(calls, 4);
    },
  );

  test(
    'a single library match can fill an otherwise empty kitchen feed',
    () async {
      final network = AppConfig.networkImagesEnabled;
      AppConfig.networkImagesEnabled = true;
      addTearDown(() => AppConfig.networkImagesEnabled = network);
      final library = RecipeApiService(
        MockClient((request) async {
          if (request.url.path.endsWith('filter.php')) {
            return http.Response('{"meals":[{"idMeal":"7"}]}', 200);
          }
          return http.Response(bowl.replaceFirst('Spinach', 'Kale'), 200);
        }),
      );
      final service = MockAiService(recipeLibrary: library);
      final kale = DemoData.inventory().first.copyWith(normalizedName: 'Kale');
      final single = await kitchenRecipes(
        inventory: [kale],
        prefs: const UserPreferences(),
        service: service,
      ).single;
      expect(single.single.title, 'Bowl');
      expect(single.single.availableIngredients.single.name, 'Kale');
      final updates = await kitchenRecipes(
        inventory: [
          kale,
          DemoData.inventory().first.copyWith(normalizedName: 'Rice'),
        ],
        prefs: const UserPreferences(),
        service: service,
      ).toList();
      expect(updates, hasLength(2));
      expect(updates.first.first.id, startsWith('local-'));
      expect(updates.last.map((r) => r.title), [
        ...updates.first.map((r) => r.title),
        'Bowl',
      ]);
    },
  );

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
