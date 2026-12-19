import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../../models/recipe.dart';
import '../../models/user_preferences.dart';
import '../frigo_api.dart';
import 'ingredients.dart';
import 'recipe_diet.dart';
import 'recipe_steps.dart';

class RecipeLibraryUnavailable implements Exception {
  const RecipeLibraryUnavailable();
}

/// Direct library access is reserved for development fixtures and previews.
class RecipeApiService {
  RecipeApiService(this._http) : _api = null;
  RecipeApiService.hosted(this._api) : _http = null;
  final http.Client? _http;
  final FrigoApi? _api;
  bool get available => _api != null || _http != null;
  static final _mealId = RegExp(r'^\d{1,12}$');
  final _uuid = const Uuid();
  static const _base = 'https://www.themealdb.com/api/json/v1/1';

  final Map<String, Recipe> _lookupCache = {};

  Future<List<dynamic>> _meals(String path, Stopwatch elapsed) async {
    const budget = Duration(seconds: 10);
    const perRequest = Duration(seconds: 5);
    final remaining = budget - elapsed.elapsed;
    if (remaining <= Duration.zero) throw const RecipeLibraryUnavailable();
    final timeout = remaining < perRequest ? remaining : perRequest;
    final api = _api;
    final dynamic body;
    if (api != null) {
      body = await api.post('/v1/recipes', {'query': path}, timeout: timeout);
    } else {
      final client = _http;
      if (client == null) throw const RecipeLibraryUnavailable();
      final response = await client
          .get(Uri.parse('$_base/$path'))
          .timeout(timeout);
      if (response.statusCode != 200) throw const RecipeLibraryUnavailable();
      body = jsonDecode(utf8.decode(response.bodyBytes));
    }
    if (body is! Map || !body.containsKey('meals')) {
      throw const RecipeLibraryUnavailable();
    }
    // The library returns null for an ingredient with no matching dishes.
    return body['meals'] as List? ?? const [];
  }

  /// Recipes built around what the user actually has, expiring items first.
  Future<List<Recipe>> discoverByInventory({
    required List<String> inventoryNames,
    List<String> prioritise = const [],
    DietPreference diet = DietPreference.none,
    List<String> exclude = const [],
    int want = 12,
  }) async {
    final seeds = <String>[
      ...prioritise,
      ...inventoryNames,
    ].map(_ingredientKey).where((s) => s.isNotEmpty).toSet().take(7).toList();
    if (seeds.isEmpty) return const [];

    final elapsed = Stopwatch()..start();
    final ids = <String>{};
    for (final seed in seeds) {
      try {
        final meals = await _meals('filter.php?i=$seed', elapsed);
        for (final meal in meals.take(8)) {
          final id = (meal as Map)['idMeal'];
          if (id is String && _mealId.hasMatch(id)) ids.add(id);
        }
      } catch (_) {
        // Resolve earlier hits from cache without sending more requests.
        ids.removeWhere((id) => !_lookupCache.containsKey(id));
        break;
      }
      if (ids.length >= want * 3) break;
    }

    final available = recipeStock(inventoryNames);
    final soon = recipeStock(prioritise);
    final recipes = <Recipe>[];
    for (final id in ids) {
      final Recipe? r;
      try {
        r = await _lookup(id, available, soon, elapsed);
      } catch (_) {
        break;
      }
      if (r == null) continue;
      if (!RecipeDiet.allowsRecipe(r, diet: diet, exclude: exclude)) {
        continue;
      }
      recipes.add(r);
      if (recipes.length >= want * 2) break;
    }

    recipes.sort((a, b) => b.availabilityRatio.compareTo(a.availabilityRatio));
    return recipes.take(want).toList();
  }

  /// A random grab-bag for the "discover more" section.
  Future<List<Recipe>> random({
    int count = 8,
    DietPreference diet = DietPreference.none,
    List<String> exclude = const [],
    List<String> inventoryNames = const [],
  }) async {
    final available = recipeStock(inventoryNames);
    final out = <Recipe>[];
    final elapsed = Stopwatch()..start();
    // Allow some duplicates and diet rejections, but stop at the first
    // service failure. A slow connection shares one budget across the batch.
    for (
      var attempt = 0;
      attempt < count * 2 && out.length < count;
      attempt++
    ) {
      try {
        final meals = await _meals('random.php', elapsed);
        if (meals.isEmpty) throw const RecipeLibraryUnavailable();
        final recipe = _parseMeal(meals.first, available, {});
        if (recipe == null || out.any((e) => e.title == recipe.title)) continue;
        if (RecipeDiet.allowsRecipe(recipe, diet: diet, exclude: exclude)) {
          out.add(recipe);
        }
      } catch (_) {
        if (out.isEmpty) throw const RecipeLibraryUnavailable();
        break;
      }
    }
    return out;
  }

  // --- internals ------------------------------------------------------------
  Future<Recipe?> _lookup(
    String id,
    Set<String> available,
    Set<String> soon,
    Stopwatch elapsed,
  ) async {
    if (_lookupCache.containsKey(id)) {
      return _reconcile(_lookupCache[id]!, available, soon);
    }
    final meals = await _meals('lookup.php?i=$id', elapsed);
    if (meals.isEmpty) return null;
    final recipe = _parseMeal(meals.first, available, soon);
    if (recipe != null) _lookupCache[id] = recipe;
    return recipe;
  }

  Recipe _reconcile(Recipe r, Set<String> available, Set<String> soon) {
    final ings = r.ingredients.map((i) {
      final key = recipeFoodKey(i.name);
      final have = available.contains(key);
      return i.copyWith(available: have, useSoon: have && soon.contains(key));
    }).toList();
    return Recipe(
      id: r.id,
      title: r.title,
      description: r.description,
      cookingMinutes: r.cookingMinutes,
      heroEmoji: r.heroEmoji,
      tags: r.tags,
      steps: r.steps,
      ingredients: ings,
      imageUrl: r.imageUrl,
    );
  }

  Recipe? _parseMeal(
    Map<String, dynamic> m,
    Set<String> available,
    Set<String> soon,
  ) {
    final title = (m['strMeal'] as String?)?.trim();
    if (title == null || title.isEmpty) return null;

    final ingredients = <RecipeIngredient>[];
    for (var i = 1; i <= 20; i++) {
      final name = (m['strIngredient$i'] as String?)?.trim() ?? '';
      if (name.isEmpty || name.toLowerCase() == 'null') continue;
      final measure = (m['strMeasure$i'] as String?)?.trim();
      final key = recipeFoodKey(name);
      final have = available.contains(key);
      ingredients.add(
        RecipeIngredient(
          name: name,
          quantityLabel: (measure == null || measure.isEmpty || measure == ' ')
              ? null
              : measure,
          available: have,
          useSoon: have && soon.contains(key),
        ),
      );
    }
    if (ingredients.isEmpty) return null;

    final tags = <String>{
      if ((m['strCategory'] as String?)?.isNotEmpty == true) m['strCategory'],
      if ((m['strArea'] as String?)?.isNotEmpty == true) m['strArea'],
      ...((m['strTags'] as String?) ?? '').split(',').map((e) => e.trim()),
    }.where((e) => e.isNotEmpty).take(4).cast<String>().toList();

    final instr = (m['strInstructions'] as String?) ?? '';
    final steps = parseRecipeInstructions(instr);
    if (steps.isEmpty) return null;
    final id = m['idMeal'];
    final image = Uri.tryParse(m['strMealThumb'] as String? ?? '');
    final trusted =
        image != null &&
        image.scheme == 'https' &&
        const {'www.themealdb.com', 'themealdb.com'}.contains(image.host) &&
        image.userInfo.isEmpty &&
        !image.hasPort &&
        image.path.startsWith('/images/media/meals/');
    return Recipe(
      id: id is String && _mealId.hasMatch(id) ? 'meal-$id' : _uuid.v4(),
      title: title,
      description: (m['strArea'] as String?)?.isNotEmpty == true
          ? '${m['strArea']} · ${m['strCategory'] ?? 'recipe'}'
          : (m['strCategory'] as String? ?? ''),
      cookingMinutes: _estimateMinutes(instr, m['strCategory'] as String?),
      heroEmoji: _emojiFor(m['strCategory'] as String?),
      tags: tags,
      steps: steps,
      ingredients: ingredients,
      imageUrl: trusted ? image.toString() : null,
    );
  }

  int _estimateMinutes(String instr, String? category) {
    final s = instr.toLowerCase();
    if (s.contains('overnight') ||
        s.contains('slow cook') ||
        s.contains('slow-cook')) {
      return 240;
    }
    final minutes = instructionMinutes(s);
    if (minutes != null) return minutes.clamp(5, 240);
    return switch (category?.toLowerCase()) {
      'breakfast' || 'side' || 'starter' || 'dessert' => 20,
      'beef' || 'lamb' || 'pork' => 60,
      _ => 35,
    };
  }

  String _emojiFor(String? category) => switch (category?.toLowerCase()) {
    'beef' => '🥩',
    'chicken' => '🍗',
    'pork' => '🥓',
    'lamb' || 'goat' => '🍖',
    'seafood' => '🐟',
    'pasta' => '🍝',
    'vegetarian' || 'vegan' => '🥗',
    'dessert' => '🍰',
    'breakfast' => '🍳',
    'side' || 'starter' => '🥘',
    _ => '🍽️',
  };

  static const _stop = {
    'the',
    'and',
    'with',
    'fresh',
    'organic',
    'large',
    'small',
    'boneless',
    'skinless',
    'of',
    'a',
    'ground',
    'whole',
    'baby',
    'sweet',
    'red',
    'green',
    'yellow',
    'mini',
    'jumbo',
    'can',
    'canned',
    'jar',
    'bag',
    'pack',
  };

  String _ingredientKey(String name) {
    final words = recipeFoodKey(name)
        .replaceAll(RegExp(r'[^a-z\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length > 2 && !_stop.contains(w))
        .toList();
    if (words.isEmpty) return '';
    // TheMealDB expects underscores for multi-word ingredients.
    return words.take(2).join('_');
  }

  /// Test hook.
  String debugIngredientKey(String n) => _ingredientKey(n);
}
