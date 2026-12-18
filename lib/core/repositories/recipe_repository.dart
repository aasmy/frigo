import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/enums.dart';
import '../models/inventory_item.dart';
import '../models/recipe.dart';
import '../models/user_preferences.dart';
import '../providers/service_providers.dart';
import '../services/ai/ai_service.dart';
import '../services/ai/mock_ai_service.dart';
import '../services/local_store.dart';
import '../services/recipes/recipe_api_service.dart';
import '../services/recipes/recipe_diet.dart';
import 'inventory_repository.dart';
import 'preferences_repository.dart';

/// Final safety net — drop anything that violates the user's diet / allergies
/// no matter which source produced it (Gemini, TheMealDB or a template).
List<Recipe> _filterDiet(
  List<Recipe> recipes,
  DietPreference diet,
  List<String> exclude,
) {
  if (diet == DietPreference.none && exclude.isEmpty) return recipes;
  return recipes.where((r) {
    final hay =
        '${r.title} ${r.tags.join(' ')} ${r.ingredients.map((e) => e.name).join(' ')}';
    return RecipeDiet.allows(hay, diet: diet, exclude: exclude);
  }).toList();
}

List<RecipeRequestItem> _toRequest(List<InventoryItem> items) => items
    .map(
      (i) => RecipeRequestItem(
        name: i.displayName,
        quantity: i.quantity,
        unit: i.unit,
        expiresInDays: i.status == FreshnessStatus.frozen
            ? null
            : i.daysUntilExpiration,
      ),
    )
    .toList();

/// Keep the first meal stable while additional recipes arrive.
Stream<List<Recipe>> kitchenRecipes({
  required List<InventoryItem> inventory,
  required UserPreferences prefs,
  required AiService service,
  List<String> prioritise = const [],
}) async* {
  final items = _toRequest(
    inventory.where((i) => i.status != FreshnessStatus.expired).toList(),
  );
  if (items.isEmpty) {
    yield const [];
    return;
  }
  final limit = prefs.maxCookingTime.minutes;
  List<Recipe> allowed(List<Recipe> recipes) => _filterDiet(
    recipes,
    prefs.diet,
    prefs.excludedIngredients,
  ).where((r) => limit == null || r.cookingMinutes <= limit).toList();
  final local = allowed(
    MockAiService.localRecipes(
      inventory: items,
      prioritiseNames: prioritise,
      diet: prefs.diet,
      maxMinutes: limit,
      excludedIngredients: prefs.excludedIngredients,
    ),
  );
  if (local.isNotEmpty) yield local;
  List<Recipe> suggestions;
  try {
    suggestions = await service.generateRecipes(
      inventory: items,
      prioritiseNames: prioritise,
      diet: prefs.diet,
      maxMinutes: limit,
      excludedIngredients: prefs.excludedIngredients,
    );
  } catch (_) {
    if (local.isEmpty) rethrow;
    return;
  }
  final seen = local.map((r) => r.title.trim().toLowerCase()).toSet();
  final extras = allowed(
    suggestions,
  ).where((r) => seen.add(r.title.trim().toLowerCase())).toList();
  if (local.isEmpty || extras.isNotEmpty) yield [...local, ...extras];
}

final recipeSuggestionsProvider = StreamProvider.autoDispose<List<Recipe>>(
  (ref) => kitchenRecipes(
    inventory: ref.watch(inventoryProvider),
    prefs: ref.watch(preferencesProvider),
    service: ref.watch(aiServiceProvider),
  ),
);

/// "Discover more" — a bigger, browsable feed of real recipes from TheMealDB,
/// still respecting diet + allergies. Appends a fresh batch each call.
class DiscoverMoreNotifier extends AutoDisposeAsyncNotifier<List<Recipe>> {
  @override
  Future<List<Recipe>> build() {
    ref.watch(preferencesProvider);
    ref.watch(inventoryProvider);
    return _load([]);
  }

  Future<void> loadMore() async {
    if (state.isLoading) return;
    final current = state.valueOrNull ?? [];
    state = const AsyncLoading<List<Recipe>>().copyWithPrevious(state);
    state = await AsyncValue.guard(() => _load(current));
  }

  Future<List<Recipe>> _load(List<Recipe> existing) async {
    final prefs = ref.read(preferencesProvider);
    final inventory = ref
        .read(inventoryProvider)
        .where((item) => item.status != FreshnessStatus.expired);
    final seen = existing.map((e) => e.title.toLowerCase()).toSet();

    final batch = await RecipeApiService.instance.random(
      count: 8,
      diet: prefs.diet,
      exclude: prefs.excludedIngredients,
      inventoryNames: inventory.map((i) => i.displayName).toList(),
    );
    final limit = prefs.maxCookingTime.minutes;
    final merged = [
      ...existing,
      ...batch.where(
        (r) =>
            (limit == null || r.cookingMinutes <= limit) &&
            seen.add(r.title.toLowerCase()),
      ),
    ];
    return merged;
  }
}

final discoverMoreProvider =
    AutoDisposeAsyncNotifierProvider<DiscoverMoreNotifier, List<Recipe>>(
      DiscoverMoreNotifier.new,
    );

/// Keep only dishes with a matching ingredient that needs using now.
List<InventoryItem> rescueMatches(Recipe recipe, List<InventoryItem> items) {
  Set<String> tokens(String name) => name
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9]+'))
      .where((w) => w.isNotEmpty)
      .map(
        (w) =>
            w.length > 3 && w.endsWith('s') ? w.substring(0, w.length - 1) : w,
      )
      .toSet();
  final ingredients = recipe.availableIngredients.map((i) => tokens(i.name));
  return items.where((item) {
    if (item.status != FreshnessStatus.useSoon) return false;
    final words = tokens(item.displayName);
    return words.isNotEmpty &&
        ingredients.any(
          (ing) =>
              ing.isNotEmpty &&
              (ing.containsAll(words) || words.containsAll(ing)),
        );
  }).toList();
}

final rescueRecipesProvider = StreamProvider.autoDispose<List<Recipe>>((ref) {
  final inventory = ref.watch(inventoryProvider);
  final soon = ref
      .watch(useSoonProvider)
      .where((item) => item.status == FreshnessStatus.useSoon)
      .toList();
  if (soon.isEmpty) return Stream.value(const []);
  return kitchenRecipes(
    inventory: inventory,
    prefs: ref.watch(preferencesProvider),
    service: ref.watch(aiServiceProvider),
    prioritise: soon.map((i) => i.displayName).toList(),
  ).map((recipes) {
    final ranks = {
      for (final recipe in recipes) recipe: rescueMatches(recipe, soon).length,
    };
    return recipes.where((r) => ranks[r]! > 0).toList()
      ..sort((a, b) => ranks[b]!.compareTo(ranks[a]!));
  });
});

/// Persisted log of cooked recipes (recipes_history table).
class RecipeHistoryEntry {
  const RecipeHistoryEntry({
    required this.id,
    required this.recipeName,
    required this.ingredientsUsed,
    required this.cookedAt,
  });

  final String id;
  final String recipeName;
  final List<String> ingredientsUsed;
  final DateTime cookedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'recipe_name': recipeName,
    'ingredients_used': ingredientsUsed,
    'cooked_at': cookedAt.toIso8601String(),
  };

  factory RecipeHistoryEntry.fromJson(Map<String, dynamic> json) =>
      RecipeHistoryEntry(
        id: json['id'] as String,
        recipeName: json['recipe_name'] as String,
        ingredientsUsed: (json['ingredients_used'] as List<dynamic>? ?? [])
            .cast<String>(),
        cookedAt: DateTime.parse(json['cooked_at'] as String),
      );
}

class RecipeHistoryNotifier extends Notifier<List<RecipeHistoryEntry>> {
  late final LocalStore _store;
  final _uuid = const Uuid();

  @override
  List<RecipeHistoryEntry> build() {
    _store = ref.watch(localStoreProvider);
    return _store
        .readList(LocalStore.kRecipeHistory)
        .map(RecipeHistoryEntry.fromJson)
        .toList();
  }

  void Function() record(Recipe recipe, {required List<String> used}) {
    final before = state;
    final entry = RecipeHistoryEntry(
      id: _uuid.v4(),
      recipeName: recipe.title,
      ingredientsUsed: used,
      cookedAt: DateTime.now(),
    );
    _write([entry, ...before].take(50).toList());
    return () {
      if (state.isEmpty || state.first.id != entry.id) return;
      _write(before);
    };
  }

  void _write(List<RecipeHistoryEntry> next) {
    state = List.unmodifiable(next);
    _store.writeList(
      LocalStore.kRecipeHistory,
      next.map((e) => e.toJson()).toList(),
    );
  }

  /// Titles cooked in the last few days, so suggestions can avoid repeats.
  List<String> get recentTitles => state
      .where((e) => DateTime.now().difference(e.cookedAt).inDays < 4)
      .map((e) => e.recipeName)
      .toList();
}

final recipeHistoryProvider =
    NotifierProvider<RecipeHistoryNotifier, List<RecipeHistoryEntry>>(
      RecipeHistoryNotifier.new,
    );
