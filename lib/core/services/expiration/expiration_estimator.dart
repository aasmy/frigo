import '../../models/enums.dart';
import '../../models/shelf_life_estimate.dart';
import '../ai/food_knowledge_base.dart';
import '../recipes/ingredients.dart';

/// Pure, synchronous shelf-life fallback.
///
/// The primary path is [AiService.estimateShelfLife]; this is used when the AI
/// call fails or hasn't been wired up, so the app always has *some* estimate.
class ExpirationEstimator {
  const ExpirationEstimator._();

  static ShelfLifeEstimate estimate({
    required String name,
    required FoodCategory category,
    required StorageLocation storage,
    bool opened = false,
  }) {
    if (storage == StorageLocation.freezer) {
      return const ShelfLifeEstimate(
        estimatedDays: 120,
        confidence: EstimateConfidence.low,
        notes: 'Frozen — keeps for months.',
      );
    }

    final n = groceryLookupName(name);
    int days = switch (category) {
      FoodCategory.meat => 2,
      FoodCategory.dairy => 9,
      FoodCategory.produce => 6,
      FoodCategory.bakery => 5,
      FoodCategory.grains => 180,
      FoodCategory.pantry => 240,
      FoodCategory.snacks => 90,
      FoodCategory.frozen => 120,
      FoodCategory.other => 14,
    };

    final tokens = n.split(RegExp(r'[^a-z]+'));
    if (tokens.any(
      const {'eggplant', 'eggplants', 'aubergine', 'aubergines'}.contains,
    )) {
      days = FoodKnowledgeBase.eggplantDays;
    } else if (tokens.contains('kale')) {
      days = FoodKnowledgeBase.kaleDays;
    } else if (suppliedIngredients(n).contains('eggs')) {
      days = 28;
    }
    if (suppliedIngredients(n).contains('milk')) {
      final cold = storage == StorageLocation.fridge;
      return ShelfLifeEstimate(
        estimatedDays: cold
            ? (opened ? 5 : FoodKnowledgeBase.refrigeratedMilkDays)
            : 0,
        confidence: EstimateConfidence.low,
        notes: cold ? '' : 'Fresh milk needs refrigeration.',
      );
    } else if (n.contains('milk')) {
      days = 8;
    }
    if (n.contains('yogurt')) days = 12;
    if (n.contains('banana')) days = storage == StorageLocation.counter ? 5 : 7;
    if (n.contains('avocado')) days = storage == StorageLocation.fridge ? 5 : 3;
    if (n.contains('spinach') ||
        n.contains('greens') ||
        n.contains('lettuce')) {
      days = 4;
    }
    if (n.contains('bread')) days = 5;

    return ShelfLifeEstimate(
      estimatedDays: days,
      confidence: EstimateConfidence.low,
      notes: '',
    );
  }

  static DateTime expirationDate({
    required DateTime purchaseDate,
    required int estimatedDays,
  }) => DateTime(
    purchaseDate.year,
    purchaseDate.month,
    purchaseDate.day + estimatedDays,
  );
}
