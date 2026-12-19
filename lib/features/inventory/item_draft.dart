import '../../core/models/enums.dart';
import '../../core/models/inventory_item.dart';
import '../../core/services/ai/food_knowledge_base.dart';
import '../../core/services/ai/text_normalizer.dart';
import '../../core/services/expiration/expiration_estimator.dart';
import '../../core/services/recipes/ingredients.dart';

/// Suggestions follow the current name. An explicit choice always wins.
class ItemDraft {
  ItemDraft(this.original) : name = original?.displayName ?? '';

  final InventoryItem? original;
  String name;
  String? chosenUnit;
  FoodCategory? chosenCategory;
  StorageLocation? chosenStorage;
  FoodEntry? _suggestion;

  bool get sameFood => original?.displayName == name;
  FoodCategory get category =>
      chosenCategory ??
      (sameFood
          ? original!.category
          : _suggestion?.category ?? FoodCategory.other);

  String get unit {
    if (chosenUnit != null) return chosenUnit!;
    if (sameFood) return original!.unit;
    final suggested = _suggestion?.unit ?? 'piece';
    // A package rarely contains just one gram or millilitre. Keep actual
    // measurements on a renamed batch, including larger compatible units.
    final previous = original?.unit;
    if (suggested == 'g') {
      if (previous != null &&
          const {'g', 'kg', 'lb', 'oz'}.contains(previous)) {
        return previous;
      }
      return 'package';
    }
    if (suggested == 'mL') {
      if (previous != null && const {'L', 'mL'}.contains(previous)) {
        return previous;
      }
      return 'package';
    }
    return suggested;
  }

  StorageLocation get storage {
    if (chosenStorage != null) return chosenStorage!;
    if (sameFood && original!.category == category) {
      return original!.storageLocation;
    }
    if (keepRefrigerated(name)) return StorageLocation.fridge;
    if (_suggestion?.category == category) return _suggestion!.storage;
    return switch (category) {
      FoodCategory.frozen => StorageLocation.freezer,
      FoodCategory.meat ||
      FoodCategory.dairy ||
      FoodCategory.drinks ||
      FoodCategory.produce => StorageLocation.fridge,
      FoodCategory.bakery => StorageLocation.counter,
      _ => StorageLocation.pantry,
    };
  }

  void rename(String input) {
    name = input.trim();
    final key = groceryLookupName(name);
    final lookup = key == 'cheese' ? 'cheddar cheese' : key;
    _suggestion = lookup.length < 3 || sameFood
        ? null
        : FoodKnowledgeBase.recognise(
            ReceiptTextTools.expand(ReceiptTextTools.tokenize(lookup)),
          )?.entry;
  }

  static double? amount(String input) {
    final value = _number(input);
    return value != null && value > 0 ? value : null;
  }

  static double? remaining(String input, double original) {
    final value = _number(input);
    return value != null && value <= original ? value : null;
  }

  static double? linePrice(String input, int decimals) {
    final value = _number(input);
    if (value == null) return null;
    final parts = input.trim().split(RegExp('[.,٫]'));
    if (parts.length > 1 && parts.last.length > decimals) return null;
    return value;
  }

  static double? _number(String input) {
    final plain = input.trim().replaceAll(RegExp('[,٫]'), '.').replaceAllMapped(
      RegExp('[٠-٩۰-۹]'),
      (match) {
        final code = match[0]!.codeUnitAt(0);
        return (code - (code >= 0x06f0 ? 0x06f0 : 0x0660)).toString();
      },
    );
    if (!RegExp(r'^\d*\.?\d*$').hasMatch(plain)) return null;
    final value = double.tryParse(plain);
    return value != null && value.isFinite ? value : null;
  }

  bool get unchilledMeat =>
      ExpirationEstimator.unchilledMeat(category, storage);

  /// Check the date before a move replaces the old storage estimate.
  /// A previously frozen item may have been frozen before that date.
  DateTime? pastDateBeforeFreezing(DateTime today, DateTime? packageDate) {
    if (storage != StorageLocation.freezer ||
        original?.storageLocation == StorageLocation.freezer) {
      return null;
    }
    final date = packageDate ?? original?.estimatedExpirationDate;
    if (date == null) return null;
    final day = DateTime.utc(today.year, today.month, today.day);
    return DateTime.utc(date.year, date.month, date.day).isBefore(day)
        ? date
        : null;
  }

  DateTime? estimate(DateTime now) {
    if (unchilledMeat || needsCanLabel(name)) return null;
    if (sameFood &&
        original!.category == category &&
        original!.storageLocation == storage) {
      return original!.estimatedExpirationDate;
    }
    final days = ExpirationEstimator.estimate(
      name: name,
      suggestion: _suggestion,
      category: category,
      storage: storage,
    ).estimatedDays;
    return ExpirationEstimator.expirationDate(
      purchaseDate: original?.purchaseDate ?? now,
      estimatedDays: days,
    );
  }
}
