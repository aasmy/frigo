import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/config/demo_data.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/recipe.dart';
import 'package:pantry_ai/core/models/user_preferences.dart';
import 'package:pantry_ai/core/repositories/recipe_repository.dart';
import 'package:pantry_ai/core/services/ai/ai_service.dart';
import 'package:pantry_ai/core/services/ai/mock_ai_service.dart';

class _Delayed extends MockAiService {
  final result = Completer<List<Recipe>>();
  @override
  Future<List<Recipe>> generateRecipes({
    required List<RecipeRequestItem> inventory,
    List<String> prioritiseNames = const [],
    DietPreference diet = DietPreference.none,
    int? maxMinutes,
    List<String> excludedIngredients = const [],
    List<String> avoidTitles = const [],
  }) => result.future;
}

Recipe _idea(String title, {int minutes = 12}) => Recipe(
  id: title,
  title: title,
  cookingMinutes: minutes,
  ingredients: const [],
  steps: const [],
);

void main() {
  test('rescue uses current lots and whole ingredient words', () {
    final original = DemoData.inventory().first;
    final spinach = original.copyWith(
      normalizedName: 'Baby Spinach',
      manualStatus: FreshnessStatus.useSoon,
    );
    final eggs = original.copyWith(
      normalizedName: 'Eggs',
      manualStatus: FreshnessStatus.useSoon,
    );
    const dish = Recipe(
      id: 'x',
      title: 'Vegetables',
      cookingMinutes: 10,
      ingredients: [
        RecipeIngredient(name: 'Spinach', available: true),
        RecipeIngredient(name: 'Eggplant', available: true),
      ],
      steps: [],
    );
    expect(
      rescueMatches(dish, [
        spinach,
        eggs,
        spinach.copyWith(manualStatus: FreshnessStatus.expired),
        spinach.copyWith(manualStatus: FreshnessStatus.frozen),
      ]),
      [spinach],
    );
  });
  test(
    'local meals appear first and remain in place after filtered results',
    () async {
      final service = _Delayed();
      final meals = StreamIterator(
        kitchenRecipes(
          inventory: DemoData.inventory(),
          prefs: const UserPreferences(
            maxCookingTime: MaxCookingTime.under30,
            excludedIngredients: ['peanuts'],
          ),
          service: service,
        ),
      );
      expect(await meals.moveNext(), isTrue);
      final local = meals.current;
      expect(local, isNotEmpty);
      expect(service.result.isCompleted, isFalse);
      service.result.complete([
        _idea('  ${local.first.title.toLowerCase()}  '),
        _idea('Peanuts'),
        _idea('Slow', minutes: 50),
        _idea('New bowl'),
      ]);
      expect(await meals.moveNext(), isTrue);
      expect(meals.current.take(local.length), orderedEquals(local));
      expect(meals.current.length, local.length + 1);
      expect(meals.current.last.title, 'New bowl');
      expect(await meals.moveNext(), isFalse);
    },
  );
  test('an outage keeps the local meals usable', () async {
    final service = _Delayed();
    final meals = StreamIterator(
      kitchenRecipes(
        inventory: DemoData.inventory(),
        prefs: const UserPreferences(),
        service: service,
      ),
    );
    expect(await meals.moveNext(), isTrue);
    final waiting = meals.moveNext();
    await Future<void>.delayed(Duration.zero);
    service.result.completeError(const AiException('Offline'));
    expect(await waiting, isFalse);
  });
  test('past-estimate food alone does not trigger meal ideas', () async {
    final expired = DemoData.inventory().first.copyWith(
      manualStatus: FreshnessStatus.expired,
    );
    final ideas = await kitchenRecipes(
      inventory: [expired],
      prefs: const UserPreferences(),
      service: _Delayed(),
    ).single;
    expect(ideas, isEmpty);
  });
}
