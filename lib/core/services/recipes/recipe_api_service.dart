import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../../models/recipe.dart';
import '../../models/user_preferences.dart';
import 'ingredients.dart';
import 'recipe_diet.dart';

class RecipeLibraryUnavailable implements Exception {
  const RecipeLibraryUnavailable();
}

/// Real recipe data from TheMealDB (free, no key). Used to give the Recipes tab
/// far more variety than the built-in templates, and as a "discover more" feed.
class RecipeApiService {
  RecipeApiService(this._http);
  static final RecipeApiService instance = RecipeApiService(http.Client());

  final http.Client _http;
  final _uuid = const Uuid();
  static const _base = 'https://www.themealdb.com/api/json/v1/1';

  final Map<String, Recipe> _lookupCache = {};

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

    final ids = <String>{};
    for (final seed in seeds) {
      try {
        final res = await _http
            .get(Uri.parse('$_base/filter.php?i=$seed'))
            .timeout(const Duration(seconds: 5));
        if (res.statusCode != 200) continue;
        final meals = (jsonDecode(res.body) as Map)['meals'];
        if (meals is List) {
          for (final m in meals.take(8)) {
            final id = (m as Map)['idMeal'];
            if (id is String) ids.add(id);
          }
        }
      } catch (e) {
        debugPrint('themealdb filter($seed) failed: $e');
      }
      if (ids.length > want * 3) break;
    }

    final available = recipeStock(inventoryNames);
    final soon = recipeStock(prioritise);
    final recipes = <Recipe>[];
    for (final id in ids) {
      final r = await _lookup(id, available, soon);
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
    const budget = Duration(seconds: 10);
    const perRequest = Duration(seconds: 5);
    final elapsed = Stopwatch()..start();
    // Allow some duplicates and diet rejections, but stop at the first
    // service failure. A slow connection shares one budget across the batch.
    for (var attempt = 0; attempt < count * 2 && out.length < count; attempt++) {
      final remaining = budget - elapsed.elapsed;
      if (remaining <= Duration.zero) {
        if (out.isEmpty) throw const RecipeLibraryUnavailable();
        break;
      }
      try {
        final response = await _http
            .get(Uri.parse('$_base/random.php'))
            .timeout(remaining < perRequest ? remaining : perRequest);
        if (response.statusCode != 200) throw const RecipeLibraryUnavailable();
        final body = jsonDecode(response.body);
        final meals = body is Map ? body['meals'] : null;
        if (meals is! List || meals.isEmpty || meals.first is! Map<String, dynamic>) {
          throw const RecipeLibraryUnavailable();
        }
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
      String id, Set<String> available, Set<String> soon) async {
    if (_lookupCache.containsKey(id)) {
      return _reconcile(_lookupCache[id]!, available, soon);
    }
    try {
      final res = await _http
          .get(Uri.parse('$_base/lookup.php?i=$id'))
          .timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return null;
      final meals = (jsonDecode(res.body) as Map)['meals'];
      if (meals is! List || meals.isEmpty) return null;
      final r = _parseMeal(meals.first as Map<String, dynamic>, available, soon);
      if (r != null) _lookupCache[id] = r;
      return r;
    } catch (e) {
      debugPrint('themealdb lookup($id) failed: $e');
      return null;
    }
  }

  Recipe _reconcile(Recipe r, Set<String> available, Set<String> soon) {
    final ings = r.ingredients.map((i) {
      final key = recipeFoodKey(i.name);
      final have = available.contains(key);
      return i.copyWith(
        available: have,
        useSoon: have && soon.contains(key),
      );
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
      Map<String, dynamic> m, Set<String> available, Set<String> soon) {
    final title = (m['strMeal'] as String?)?.trim();
    if (title == null || title.isEmpty) return null;

    final ingredients = <RecipeIngredient>[];
    for (var i = 1; i <= 20; i++) {
      final name = (m['strIngredient$i'] as String?)?.trim() ?? '';
      if (name.isEmpty || name.toLowerCase() == 'null') continue;
      final measure = (m['strMeasure$i'] as String?)?.trim();
      final key = recipeFoodKey(name);
      final have = available.contains(key);
      ingredients.add(RecipeIngredient(
        name: name,
        quantityLabel:
            (measure == null || measure.isEmpty || measure == ' ') ? null : measure,
        available: have,
        useSoon: have && soon.contains(key),
      ));
    }
    if (ingredients.isEmpty) return null;

    final tags = <String>{
      if ((m['strCategory'] as String?)?.isNotEmpty == true) m['strCategory'],
      if ((m['strArea'] as String?)?.isNotEmpty == true) m['strArea'],
      ...((m['strTags'] as String?) ?? '').split(',').map((e) => e.trim()),
    }.where((e) => e.isNotEmpty).take(4).cast<String>().toList();

    final instr = (m['strInstructions'] as String?) ?? '';
    return Recipe(
      id: _uuid.v4(),
      title: title,
      description: (m['strArea'] as String?)?.isNotEmpty == true
          ? '${m['strArea']} · ${m['strCategory'] ?? 'recipe'}'
          : (m['strCategory'] as String? ?? ''),
      cookingMinutes: _estimateMinutes(instr, m['strCategory'] as String?),
      heroEmoji: _emojiFor(m['strCategory'] as String?),
      tags: tags,
      steps: _steps(instr),
      ingredients: ingredients,
      imageUrl: (m['strMealThumb'] as String?),
    );
  }

  List<String> _steps(String instr) {
    var parts = instr
        .replaceAll('\r\n', '\n')
        .split(RegExp(r'\n+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (parts.length < 2) {
      parts = instr
          .split(RegExp(r'(?<=[.!?])\s+(?=[A-Z0-9])'))
          .map((s) => s.trim())
          .where((s) => s.length > 3)
          .toList();
    }
    return parts
        .map((s) => s.replaceFirst(RegExp(r'^(step\s*)?\d+[\.\):]\s*',
            caseSensitive: false), ''))
        .take(10)
        .toList();
  }

  int _estimateMinutes(String instr, String? category) {
    final s = instr.toLowerCase();
    if (s.contains('overnight') || s.contains('slow cook') ||
        s.contains('slow-cook')) {
      return 240;
    }
    var total = 0;
    for (final m
        in RegExp(r'(\d+)\s*(hour|hr|minute|min)').allMatches(s).take(4)) {
      final n = int.tryParse(m.group(1)!) ?? 0;
      total += m.group(2)!.startsWith('h') ? n * 60 : n;
    }
    if (total > 0) return total.clamp(5, 240);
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
    'the', 'and', 'with', 'fresh', 'organic', 'large', 'small', 'boneless',
    'skinless', 'of', 'a', 'ground', 'whole', 'baby', 'sweet', 'red', 'green',
    'yellow', 'mini', 'jumbo', 'can', 'canned', 'jar', 'bag', 'pack',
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
