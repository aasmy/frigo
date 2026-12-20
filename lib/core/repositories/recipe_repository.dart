import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/enums.dart';
import '../models/inventory_item.dart';
import '../models/recipe.dart';
import '../models/user_preferences.dart';
import '../providers/service_providers.dart';
import '../services/ai/ai_service.dart';
import '../services/ai/chat_recipes.dart';
import '../services/ai/mock_ai_service.dart';
import '../services/ai/recipe_templates.dart';
import '../services/local_store.dart';
import '../services/recipes/ingredients.dart';
import '../services/recipes/recipe_diet.dart';
import 'inventory_repository.dart';
import 'preferences_repository.dart';

/// Apply the same preferences to cached and newly generated meals.
List<Recipe> _filterDiet(
  List<Recipe> recipes,
  DietPreference diet,
  List<String> exclude,
) {
  if (diet == DietPreference.none && exclude.isEmpty) return recipes;
  return recipes
      .where((r) => RecipeDiet.allowsRecipe(r, diet: diet, exclude: exclude))
      .toList();
}

/// Recipe cards and answers about their ingredients use the same lots.
Iterable<InventoryItem> recipeInventory(Iterable<InventoryItem> items) =>
    items.where(
      (i) =>
          i.status != FreshnessStatus.expired &&
          i.quantity.isFinite &&
          i.quantity > 0,
    );

List<RecipeRequestItem> _toRequest(List<InventoryItem> items) =>
    recipeInventory(items)
        .map(
          (i) => RecipeRequestItem(
            name: i.displayName,
            quantity: i.quantityKnown ? i.quantity : null,
            unit: i.unit,
            useSoonOverride: i.status == FreshnessStatus.useSoon,
            expiresInDays: i.status == FreshnessStatus.frozen
                ? null
                : i.daysUntilExpiration,
          ),
        )
        .toList();

List<Recipe> _allowed(List<Recipe> recipes, UserPreferences prefs) {
  final limit = prefs.maxCookingTime.minutes;
  return _filterDiet(
    recipes,
    prefs.diet,
    prefs.excludedIngredients,
  ).where((r) => limit == null || r.cookingMinutes <= limit).toList();
}

List<Recipe> _localMeals(
  List<RecipeRequestItem> items,
  UserPreferences prefs,
  List<String> prioritise, {
  bool includeUnmatched = false,
  List<RecipeTemplate> templates = kRecipeTemplates,
}) => _allowed(
  MockAiService.localRecipes(
    templates: templates,
    includeUnmatched: includeUnmatched,
    inventory: items,
    prioritiseNames: prioritise,
    diet: prefs.diet,
    maxMinutes: prefs.maxCookingTime.minutes,
    excludedIngredients: prefs.excludedIngredients,
  ),
  prefs,
);

/// Quick answers must never start a hosted recipe request.
final kitchenChatMealsProvider = Provider.family<List<Recipe>, bool>((
  ref,
  includeUnmatched,
) {
  final items = _toRequest(ref.watch(inventoryProvider));
  return _localMeals(
    items,
    ref.watch(preferencesProvider),
    const [],
    includeUnmatched: includeUnmatched,
  );
});

/// Chat can offer untimed methods after the illustrated recipes. Only the
/// latter have a detail screen or appear in the recipe browser.
final conversationMealsProvider = Provider.family<List<Recipe>, bool>((
  ref,
  all,
) {
  return [
    ...ref.watch(kitchenChatMealsProvider(all)),
    ..._localMeals(
      _toRequest(ref.watch(inventoryProvider)),
      ref.watch(preferencesProvider),
      const [],
      includeUnmatched: all,
      templates: chatMethods,
    ),
  ];
});

final dinnerPlanProvider = Provider<List<Recipe>>((ref) {
  final items = _toRequest(ref.watch(inventoryProvider));
  final prefs = ref.watch(preferencesProvider);
  return _localMeals(
    items,
    prefs,
    const [],
  ).where((r) => !r.tags.contains('Breakfast')).take(3).toList();
});

/// Keep the first meal stable while additional recipes arrive.
Stream<List<Recipe>> kitchenRecipes({
  required List<InventoryItem> inventory,
  required UserPreferences prefs,
  required AiService service,
  List<String> prioritise = const [],
}) async* {
  final items = _toRequest(inventory);
  if (items.isEmpty) {
    yield const [];
    return;
  }
  final limit = prefs.maxCookingTime.minutes;
  final local = _localMeals(items, prefs, prioritise);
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
  final extras = _allowed(
    suggestions,
    prefs,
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

/// Keep all current selections reachable when the library finishes loading.
List<Recipe> homeMealChoices(List<Recipe> meals, {required int hour}) {
  if (meals.isEmpty) return const [];
  final first = meals.first;
  var lead = first;
  // Never trade a ready breakfast or an expiring ingredient for a later
  // meal. Only consider already filtered matches from the local kitchen.
  if (hour >= 12 &&
      first.tags.contains('Breakfast') &&
      first.missingIngredients.isNotEmpty &&
      first.useSoonIngredients.isEmpty) {
    for (final meal in meals.skip(1)) {
      if (!meal.id.startsWith('local-') || meal.tags.contains('Breakfast')) {
        continue;
      }
      if (meal.availableIngredients.isNotEmpty &&
          meal.availabilityRatio >= first.availabilityRatio) {
        lead = meal;
        break;
      }
    }
  }
  final others = meals.where((r) => r.id != lead.id);
  return [
    lead,
    ...others.where((r) => r.id.startsWith('meal-')),
    ...others.where((r) => !r.id.startsWith('meal-')),
  ];
}

typedef RecipeBatch = ({List<Recipe> recipes, List<Recipe> added});

/// "Discover more" — a bigger, browsable feed of real recipes from TheMealDB,
/// still respecting diet + allergies. Appends a fresh batch each call.
class DiscoverMoreNotifier extends AutoDisposeAsyncNotifier<RecipeBatch> {
  int _generation = 0;

  @override
  Future<RecipeBatch> build() {
    ref.onDispose(() => _generation++);
    ref.watch(preferencesProvider);
    ref.watch(inventoryProvider);
    return _load([]);
  }

  Future<void> loadMore() async {
    if (state.isLoading) return;
    final generation = _generation;
    final previous = state;
    state = const AsyncLoading<RecipeBatch>().copyWithPrevious(previous);
    final result = await AsyncValue.guard(
      () => _load(previous.valueOrNull?.recipes ?? []),
    );
    // Discard a late batch after leaving or changing food preferences.
    if (generation != _generation) return;
    state = result.hasError ? result.copyWithPrevious(previous) : result;
  }

  Future<RecipeBatch> _load(List<Recipe> existing) async {
    final prefs = ref.read(preferencesProvider);
    final inventory = ref
        .read(inventoryProvider)
        .where((item) => item.status != FreshnessStatus.expired);
    final seen = existing.map((e) => e.title.toLowerCase()).toSet();

    final library = ref.read(recipeLibraryProvider);
    final batch = library.available
        ? await library.random(
            count: 8,
            diet: prefs.diet,
            exclude: prefs.excludedIngredients,
            inventoryNames: inventory.map((i) => i.displayName).toList(),
          )
        : _localMeals(
            _toRequest(inventory.toList()),
            prefs,
            const [],
            includeUnmatched: true,
          );
    final limit = prefs.maxCookingTime.minutes;
    final added = batch
        .where(
          (r) =>
              (limit == null || r.cookingMinutes <= limit) &&
              seen.add(r.title.toLowerCase()),
        )
        .take(8)
        .toList();
    return (recipes: [...existing, ...added], added: added);
  }
}

final discoverMoreProvider =
    AutoDisposeAsyncNotifierProvider<DiscoverMoreNotifier, RecipeBatch>(
      DiscoverMoreNotifier.new,
    );

/// Keep only dishes with a matching ingredient that needs using now.
List<InventoryItem> rescueMatches(Recipe recipe, List<InventoryItem> items) {
  final ingredients = recipe.availableIngredients
      .map((i) => recipeFoodKey(i.name))
      .toSet();
  return items
      .where(
        (item) =>
            item.status == FreshnessStatus.useSoon &&
            suppliedIngredients(item.displayName).any(ingredients.contains),
      )
      .toList();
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
