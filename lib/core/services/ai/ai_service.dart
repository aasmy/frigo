import '../../models/enums.dart';
import '../../models/receipt.dart';
import '../../models/recipe.dart';
import '../../models/shelf_life_estimate.dart';
import '../../models/user_preferences.dart';

/// Raised when an AI task fails or returns data that fails schema validation.
/// Callers should surface a friendly error and offer a manual fallback.
class AiException implements Exception {
  const AiException(this.message, {this.recoverable = true});
  final String message;
  final bool recoverable;
  @override
  String toString() => 'AiException: $message';
}

class NoGroceriesException extends AiException {
  const NoGroceriesException()
    : super("We couldn't find any groceries on this receipt.");
}

/// Result of AI Task B — normalizing one messy product name.
class NormalizationResult {
  const NormalizationResult({
    required this.normalizedName,
    required this.category,
    required this.unit,
    required this.confidence,
    this.brand,
  });

  final String normalizedName;
  final FoodCategory category;
  final String unit;
  final double confidence;
  final String? brand;
}

/// Structured input for AI Task D — recipe generation.
class RecipeRequestItem {
  const RecipeRequestItem({
    required this.name,
    required this.quantity,
    required this.unit,
    this.expiresInDays,
    this.useSoonOverride,
  });

  final String name;
  final double? quantity;
  final String unit;
  final int? expiresInDays;
  final bool? useSoonOverride;

  // A manual kitchen status is local. Never invent or alter a date for it.
  bool get useSoon {
    final days = expiresInDays;
    return useSoonOverride ?? (days != null && days >= 0 && days <= 2);
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    if (quantity != null) 'quantity': quantity,
    if (quantity != null) 'unit': unit,
    if (expiresInDays != null) 'expires_in_days': expiresInDays,
  };
}

/// The source belongs to this particular read, even when another request
/// finishes in the meantime. Only a successful hosted read uses a scan.
typedef ReceiptRead = ({Receipt receipt, bool hosted});

abstract interface class AiService {
  /// AI Task A + B: parse OCR text into a structured, normalized receipt.
  Future<ReceiptRead> parseReceipt({
    required String ocrText,
    String? alignedText,
    String? imagePath,
  });

  /// AI Task B: normalize a single name (used by Manual Add).
  Future<NormalizationResult> normalizeName(String rawName);

  /// AI Task C: estimate shelf life for a product in a given storage location.
  Future<ShelfLifeEstimate> estimateShelfLife({
    required String productName,
    required FoodCategory category,
    required DateTime purchaseDate,
    required StorageLocation storage,
    bool opened = false,
  });

  /// AI Task D: generate 3–5 recipes from current inventory.
  Future<List<Recipe>> generateRecipes({
    required List<RecipeRequestItem> inventory,
    List<String> prioritiseNames = const [],
    DietPreference diet = DietPreference.none,
    int? maxMinutes,
    List<String> excludedIngredients = const [],
    List<String> avoidTitles = const [],
  });
}
