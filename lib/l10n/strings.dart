import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../core/models/enums.dart';
import '../core/models/inventory_item.dart';
import '../core/models/recipe.dart';
import '../core/utils/formatting.dart';
import '../core/models/user_preferences.dart';
import 'generated/app_localizations.dart';

export 'generated/app_localizations.dart';

extension LocalizedContext on BuildContext {
  AppLocalizations get strings => AppLocalizations.of(this);
}

extension PreferenceLabels on AppLocalizations {
  String dietLabel(DietPreference diet) => switch (diet) {
    DietPreference.none => noPreference,
    DietPreference.halal => halal,
    DietPreference.vegetarian => vegetarian,
    DietPreference.vegan => vegan,
    DietPreference.pescatarian => pescatarian,
  };

  String cookingLimit(MaxCookingTime limit) =>
      limit.minutes == null ? anyTime : upToMinutes(limit.minutes!);
}

extension KitchenLabels on AppLocalizations {
  String greeting(DateTime now, [String? name]) {
    final label = now.hour < 12
        ? morning
        : now.hour < 17
        ? afternoon
        : evening;
    return name == null || name.isEmpty ? label : helloName(label, name);
  }

  String freshness(FreshnessStatus status) => switch (status) {
    FreshnessStatus.fresh => fresh,
    FreshnessStatus.useSoon => useSoon,
    FreshnessStatus.frozen => frozen,
    FreshnessStatus.expired => pastEstimate,
    FreshnessStatus.unknown => unknown,
  };

  String remaining(InventoryItem item) {
    if (item.status == FreshnessStatus.frozen) return frozen;
    return switch (item.daysUntilExpiration) {
      null => noDate,
      < 0 => overdue,
      0 => today,
      final n when n <= 14 => daysLeft(n),
      final n when n <= 60 => weeksLeft((n / 7).round()),
      _ => fresh,
    };
  }

  String recipeTitle(Recipe recipe) => switch (recipe.id) {
    'local-chicken-avocado-rice-bowl' => chickenRice,
    'local-creamy-chicken-pasta' => chickenPasta,
    'local-vegetable-omelette' => vegetableOmelette,
    'local-avocado-egg-toast' => avocadoToast,
    'local-one-pan-chicken-vegetables' => roastChicken,
    'local-tomato-spinach-pasta' => tomatoPasta,
    'local-greek-yogurt-breakfast-bowl' => yogurtBowl,
    'local-salmon-rice-bowl' => salmonRice,
    _ => recipe.title,
  };
}

extension InventoryLabels on AppLocalizations {
  /// Isolate mixed-direction product names, including leading quantities like 2% Milk.
  String productName(String name) =>
      localeName == 'ar' ? '\u2068$name\u2069' : name;

  String storage(StorageLocation location) => switch (location) {
    StorageLocation.fridge => fridge,
    StorageLocation.pantry => pantry,
    StorageLocation.freezer => freezer,
    StorageLocation.counter => counter,
  };

  String foodCategory(FoodCategory category) => switch (category) {
    FoodCategory.produce => produce,
    FoodCategory.dairy => dairy,
    FoodCategory.grains => grains,
    FoodCategory.meat => meat,
    FoodCategory.snacks => snacks,
    FoodCategory.frozen => frozenFood,
    FoodCategory.bakery => bakery,
    FoodCategory.pantry => pantry,
    FoodCategory.other => other,
  };

  bool matchesFood(InventoryItem item, String query) {
    if (query.isEmpty) return true;
    return [
      item.displayName,
      item.name,
      item.category.label,
      item.storageLocation.label,
      foodCategory(item.category),
      storage(item.storageLocation),
    ].any((label) => kitchenSearchKey(label).contains(query));
  }

  String dateLabel(DateTime date) => DateFormat.yMMMd(localeName).format(date);

  String amountLabel(double value) {
    final number = Fmt.quantity(value, '');
    return localeName == 'es' ? number.replaceFirst('.', ',') : number;
  }

  String quantityLabel(double value, String unit) {
    if (localeName == 'en' || unit.isEmpty) return Fmt.quantity(value, unit);
    final amount = amountLabel(value);
    final label = unitName(unit);
    if (const {'g', 'kg', 'mL', 'L', 'oz', 'lb'}.contains(unit)) {
      return '$amount $label';
    }
    return '$amount × $label';
  }
}

final _optionalMarks = RegExp(r'[\u0301\u0308\u0640\u064B-\u0652\u0670]');
final _vowels = RegExp('[áéíóúüأإآ]');
const _plain = {
  'á': 'a',
  'é': 'e',
  'í': 'i',
  'ó': 'o',
  'ú': 'u',
  'ü': 'u',
  'أ': 'ا',
  'إ': 'ا',
  'آ': 'ا',
};

/// Fold common keyboard variants only for searching. Keep stored names intact.
String kitchenSearchKey(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(_optionalMarks, '')
    .replaceAllMapped(_vowels, (match) => _plain[match[0]]!);
