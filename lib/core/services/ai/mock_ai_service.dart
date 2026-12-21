import 'dart:math';

import 'package:uuid/uuid.dart';

import '../../models/enums.dart';
import '../../models/receipt.dart';
import '../../models/recipe.dart';
import '../../models/shelf_life_estimate.dart';
import '../../models/user_preferences.dart';
import '../expiration/expiration_estimator.dart';
import '../recipes/ingredients.dart';
import '../recipes/recipe_api_service.dart';
import 'ai_service.dart';
import 'food_knowledge_base.dart';
import 'receipt_line_model.dart';
import 'receipt_parser.dart';
import 'recipe_templates.dart';
import 'text_normalizer.dart';

/// Offline stand-in for the four AI tasks.
///
/// The receipt path is a real (small) understanding pipeline, not a text echo:
/// noise stripping → abbreviation expansion → brand extraction → fuzzy match
/// against a food knowledge base → category / unit / storage inference. Swap in
/// a server-backed [AiService] and nothing in the UI changes.
class MockAiService implements AiService {
  MockAiService({
    this.latency = const Duration(milliseconds: 1100),
    RecipeApiService? recipeLibrary,
  }) : _library = recipeLibrary;

  final RecipeApiService? _library;

  final Duration latency;
  final _uuid = const Uuid();

  static const _massUnits = {'g', 'kg', 'mL', 'L'};

  // ---------------------------------------------------------------------------
  // AI Task A + B — receipt parsing & normalization
  // ---------------------------------------------------------------------------
  @override
  Future<ReceiptRead> parseReceipt({
    required String ocrText,
    String? alignedText,
    String? imagePath,
  }) async {
    await Future<void>.delayed(latency);

    if (ocrText.trim().split('\n').where((l) => l.trim().isNotEmpty).length <
        3) {
      throw const AiException("We couldn't read enough of this receipt.");
    }

    final parsed = ReceiptParser(_uuid).parse(
      alignedText ?? ocrText,
      model: imagePath == null ? null : ReceiptLineModel.bundled,
    );

    // OCR on a screen or paragraph can produce many unknown product names.
    // Keep unknown rows when at least one grocery has supporting evidence.
    if (!parsed.items.any(
      (i) =>
          i.isFood &&
          (i.price != null ||
              !i.isLowConfidence ||
              ReceiptTextTools.quantity(i.rawName).explicit),
    )) {
      throw const NoGroceriesException();
    }

    final receipt = Receipt(
      id: _uuid.v4(),
      merchant: parsed.merchant,
      purchaseDate: parsed.date ?? DateTime.now(),
      currency: parsed.currency,
      items: parsed.items,
      createdAt: DateTime.now(),
      imagePath: imagePath,
      rawOcrText: ocrText,
    );
    return (receipt: receipt, hosted: false);
  }

  // ---------------------------------------------------------------------------
  // AI Task B — single-name normalization (Manual Add)
  // ---------------------------------------------------------------------------
  @override
  Future<NormalizationResult> normalizeName(String rawName) async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final cleaned = ReceiptTextTools.stripNoise(rawName);
    final expanded = ReceiptTextTools.expand(
      ReceiptTextTools.tokenize(cleaned),
    );
    final brand = ReceiptTextTools.extractBrand(cleaned.toLowerCase());

    final match = FoodKnowledgeBase.recognise(expanded);
    if (match != null) {
      final unit = _massUnits.contains(match.entry.unit)
          ? 'package'
          : match.entry.unit;
      return NormalizationResult(
        normalizedName: match.entry.name,
        category: match.entry.category,
        unit: unit,
        confidence: match.confidence,
        brand: brand,
      );
    }

    final category = FoodKnowledgeBase.guessCategory(expanded);
    final meaningful = expanded.where((t) => !kStopwords.contains(t)).toList();
    return NormalizationResult(
      normalizedName: ReceiptTextTools.titleCase(
        (meaningful.isEmpty ? expanded : meaningful).join(' '),
      ),
      category: category,
      unit: _defaultUnitFor(category),
      confidence: 0.55,
      brand: brand,
    );
  }

  // ---------------------------------------------------------------------------
  // AI Task C — shelf-life estimation
  // ---------------------------------------------------------------------------
  @override
  Future<ShelfLifeEstimate> estimateShelfLife({
    required String productName,
    required FoodCategory category,
    required DateTime purchaseDate,
    required StorageLocation storage,
    bool opened = false,
  }) async {
    if (storage == StorageLocation.freezer) {
      return const ShelfLifeEstimate(
        estimatedDays: 120,
        confidence: EstimateConfidence.low,
        notes: 'Frozen items keep for months. Quality slowly declines.',
      );
    }

    // Prefer a knowledge-base match for the specific item.
    final lookup = groceryLookupName(productName);
    if (category == FoodCategory.meat ||
        category == FoodCategory.produce ||
        freshProteinKey(lookup) != null ||
        lookup == 'cooked rice' ||
        needsCanLabel(lookup) ||
        plantDrink(lookup) != null ||
        lookup == 'chocolate milk' ||
        suppliedIngredients(lookup).contains('milk')) {
      return ExpirationEstimator.estimate(
        name: productName,
        category: category,
        storage: storage,
        opened: opened,
      );
    }
    final expanded = ReceiptTextTools.expand(ReceiptTextTools.tokenize(lookup));
    final match = FoodKnowledgeBase.recognise(expanded);

    int days;
    var confidence = EstimateConfidence.medium;
    var notes = '';

    if (match != null) {
      days = match.entry.shelfLifeDays;
      if (lookup.contains('milk') && lookup != 'milk chocolate' && opened) {
        days = min(days, 5);
      }
      if (match.entry.category == FoodCategory.meat) {
        notes = 'Fresh raw protein — best cooked within a day or two.';
      } else if (match.entry.category == FoodCategory.produce && days <= 6) {
        notes = 'Leafy or soft produce goes fast.';
      } else if (match.entry.category == FoodCategory.grains ||
          match.entry.category == FoodCategory.pantry) {
        confidence = EstimateConfidence.low;
        notes = 'Shelf-stable — the package best-before is the real guide.';
      }
    } else {
      days = FoodKnowledgeBase.guessShelfLife(category, storage);
      confidence = EstimateConfidence.low;
    }

    if (storage == StorageLocation.pantry && category == FoodCategory.dairy) {
      days = 1;
      notes = 'This really belongs in the fridge.';
    }

    return ShelfLifeEstimate(
      estimatedDays: max(1, days),
      confidence: confidence,
      notes: notes,
    );
  }

  // ---------------------------------------------------------------------------
  // AI Task D — recipe generation
  // ---------------------------------------------------------------------------
  @override
  Future<List<Recipe>> generateRecipes({
    required List<RecipeRequestItem> inventory,
    List<String> prioritiseNames = const [],
    DietPreference diet = DietPreference.none,
    int? maxMinutes,
    List<String> excludedIngredients = const [],
    List<String> avoidTitles = const [],
  }) async {
    // Prefer real, varied recipes from TheMealDB built around the kitchen.
    final library = _library;
    if (library != null && library.available && inventory.isNotEmpty) {
      try {
        final api = await library.discoverByInventory(
          inventoryNames: inventory.map((i) => i.name).toList(),
          prioritise: prioritiseNames,
          diet: diet,
          exclude: excludedIngredients,
          want: 12,
        );
        final fresh = api
            .where(
              (r) => !avoidTitles
                  .map((e) => e.toLowerCase())
                  .contains(r.title.toLowerCase()),
            )
            .where((r) => maxMinutes == null || r.cookingMinutes <= maxMinutes)
            .toList();
        // The kitchen stream already supplies local matches first.
        if (fresh.isNotEmpty) return fresh;
      } catch (_) {
        // fall through to templates
      }
    }
    return localRecipes(
      inventory: inventory,
      prioritiseNames: prioritiseNames,
      diet: diet,
      maxMinutes: maxMinutes,
      excludedIngredients: excludedIngredients,
      avoidTitles: avoidTitles,
    );
  }

  static List<Recipe> localRecipes({
    List<RecipeTemplate> templates = kRecipeTemplates,
    bool includeUnmatched = false,
    required List<RecipeRequestItem> inventory,
    List<String> prioritiseNames = const [],
    DietPreference diet = DietPreference.none,
    int? maxMinutes,
    List<String> excludedIngredients = const [],
    List<String> avoidTitles = const [],
  }) {
    final available = recipeStock(inventory.map((i) => i.name));
    final soon = recipeStock([
      ...prioritiseNames,
      ...inventory.where((i) => i.useSoon).map((i) => i.name),
    ]);
    final avoid = avoidTitles.map((e) => e.toLowerCase()).toSet();

    final scored = <_ScoredRecipe>[];
    for (final t in templates) {
      if (diet != DietPreference.none && !t.diets.contains(diet)) continue;
      if (!t.fitsTime(maxMinutes)) continue;
      if (avoid.contains(t.title.toLowerCase())) continue;
      if (containsExcludedIngredient(
        t.allIngredients.join(' '),
        excludedIngredients,
      )) {
        continue;
      }

      final ingredients = <RecipeIngredient>[];
      var coreHave = 0;
      var soonHits = 0;
      for (final ing in t.coreIngredients) {
        final have = available.contains(ing);
        final useSoon = have && soon.contains(ing);
        if (have) coreHave++;
        if (useSoon) soonHits++;
        ingredients.add(
          RecipeIngredient(
            name: ReceiptTextTools.titleCase(ing),
            available: have,
            useSoon: useSoon,
          ),
        );
      }
      for (final ing in t.pantryIngredients) {
        final have = available.contains(ing);
        final useSoon = have && soon.contains(ing);
        if (useSoon) soonHits++;
        ingredients.add(
          RecipeIngredient(
            name: ReceiptTextTools.titleCase(ing),
            available: have,
            useSoon: useSoon,
          ),
        );
      }

      if (!includeUnmatched && coreHave == 0) continue;

      final availability =
          ingredients.where((i) => i.available).length / ingredients.length;
      final speedBonus = t.minutes == 0
          ? 0.0
          : (60 - t.minutes).clamp(0, 60) / 60.0;
      final score =
          soonHits * 3.0 +
          coreHave * 2.0 +
          availability * 4.0 +
          speedBonus * 1.5;

      scored.add(
        _ScoredRecipe(
          score: score,
          recipe: Recipe(
            id: t.id,
            title: t.title,
            description: t.description,
            cookingMinutes: t.minutes,
            heroEmoji: t.emoji,
            tags: t.tags,
            steps: t.steps,
            ingredients: ingredients,
          ),
        ),
      );
    }

    scored.sort((a, b) => b.score.compareTo(a.score));
    final top = scored.take(includeUnmatched ? scored.length : 5).toList();
    // Template recipes render as an illustrated card. We deliberately don't
    // look up a stock photo by ingredient — it tends to show a different dish.
    return top.map((s) => s.recipe).toList();
  }

  // ---------------------------------------------------------------------------
  // helpers
  // ---------------------------------------------------------------------------
  String _defaultUnitFor(FoodCategory category) => switch (category) {
    FoodCategory.meat => 'package',
    FoodCategory.dairy => 'piece',
    FoodCategory.produce => 'piece',
    FoodCategory.grains => 'package',
    FoodCategory.bakery => 'loaf',
    FoodCategory.frozen => 'bag',
    _ => 'piece',
  };
}

class _ScoredRecipe {
  _ScoredRecipe({required this.score, required this.recipe});
  final double score;
  final Recipe recipe;
}
