import '../../models/enums.dart';
import '../../models/shelf_life_estimate.dart';
import '../ai/food_knowledge_base.dart';
import '../ai/text_normalizer.dart';
import '../recipes/ingredients.dart';
import 'cooked_rice.dart';

/// Pure, synchronous shelf-life fallback.
///
/// The primary path is [AiService.estimateShelfLife]; this is used when the AI
/// call fails or hasn't been wired up, so the app always has *some* estimate.
class ExpirationEstimator {
  const ExpirationEstimator._();

  // Calendar dates cannot express the short room-temperature limit.
  // https://www.foodsafety.gov/keep-food-safe/4-steps-to-food-safety
  static bool unchilledMeat(FoodCategory category, StorageLocation storage) =>
      category == FoodCategory.meat &&
      (storage == StorageLocation.pantry || storage == StorageLocation.counter);

  static ShelfLifeEstimate estimate({
    required String name,
    required FoodCategory category,
    required StorageLocation storage,
    bool opened = false,
    FoodEntry? suggestion,
  }) {
    if (storage == StorageLocation.freezer) {
      return const ShelfLifeEstimate(
        estimatedDays: 120,
        confidence: EstimateConfidence.low,
        notes: 'Frozen — keeps for months.',
      );
    }

    final protein = freshProteinKey(name);
    if (unchilledMeat(category, storage) || protein != null) {
      // https://www.foodsafety.gov/food-safety-charts/cold-food-storage-charts
      return ShelfLifeEstimate(
        estimatedDays: storage == StorageLocation.fridge
            ? FoodKnowledgeBase.chilledProteinDays(protein)
            : 0,
        confidence: EstimateConfidence.low,
        notes: 'Keep refrigerated or frozen.',
      );
    }
    if (isCookedRice(name)) {
      // A date-only estimate through tomorrow could exceed 24 hours.
      // https://www.gov.uk/government/publications/home-food-fact-checker/home-food-fact-checker
      return const ShelfLifeEstimate(
        estimatedDays: 0,
        confidence: EstimateConfidence.low,
        notes: 'Cool quickly, refrigerate and use within 24 hours of cooking.',
      );
    }

    if (isCannedCoconutMilk(name)) {
      return const ShelfLifeEstimate(
        estimatedDays: 0,
        confidence: EstimateConfidence.low,
        notes: 'Follow the date and storage instructions on the can.',
      );
    }

    if (plantDrink(name) != null) {
      return ShelfLifeEstimate(
        estimatedDays: storage == StorageLocation.fridge
            ? FoodKnowledgeBase.plantDrinkDays
            : 0,
        confidence: EstimateConfidence.low,
        notes: 'Follow the carton date and refrigerate after opening.',
      );
    }

    final n = groceryLookupName(name);
    if (category == FoodCategory.produce || category == FoodCategory.meat) {
      final entry =
          suggestion ??
          FoodKnowledgeBase.recognise(
            ReceiptTextTools.expand(ReceiptTextTools.tokenize(n)),
          )?.entry;
      if (category == FoodCategory.meat) {
        // A partial match like "bacon" in "bacon wrapped chicken" must
        // never extend the default for an unknown cut.
        final exact =
            entry != null &&
            entry.category == category &&
            (n == entry.name.toLowerCase() || entry.keywords.contains(n));
        return ShelfLifeEstimate(
          estimatedDays: exact ? entry.shelfLifeDays : 2,
          confidence: exact
              ? EstimateConfidence.medium
              : EstimateConfidence.low,
          notes: 'Keep refrigerated or frozen.',
        );
      }
      if (entry != null && entry.category == category) {
        var days = entry.shelfLifeDays;
        if (storage == StorageLocation.counter) {
          days = (days * .8).round();
        } else if (storage != entry.storage && days > 6) {
          // A long storage estimate only applies in the suggested location.
          days = 6;
        }
        return ShelfLifeEstimate(
          estimatedDays: days,
          confidence: storage == entry.storage
              ? EstimateConfidence.medium
              : EstimateConfidence.low,
          notes: '',
        );
      }
    }
    int days = switch (category) {
      FoodCategory.meat => 2,
      FoodCategory.dairy => 9,
      FoodCategory.produce => 6,
      FoodCategory.bakery => 5,
      FoodCategory.grains => 180,
      FoodCategory.pantry => 240,
      FoodCategory.snacks => 90,
      FoodCategory.frozen => 120,
      FoodCategory.drinks => FoodKnowledgeBase.plantDrinkDays,
      FoodCategory.other => 14,
    };

    if (suppliedIngredients(n).contains('eggs')) {
      days = 28;
    }
    if (suppliedIngredients(n).contains('milk') || n == 'chocolate milk') {
      final cold = storage == StorageLocation.fridge;
      return ShelfLifeEstimate(
        estimatedDays: cold
            ? (opened ? 5 : FoodKnowledgeBase.refrigeratedMilkDays)
            : 0,
        confidence: EstimateConfidence.low,
        notes: cold ? '' : 'Fresh milk needs refrigeration.',
      );
    } else if (n.contains('milk') && n != 'milk chocolate') {
      days = 8;
    }
    if (n.contains('yogurt')) days = 12;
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
