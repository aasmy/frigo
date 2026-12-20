import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' show Bidi, DateFormat, NumberFormat;

import '../core/models/enums.dart';
import '../core/models/inventory_item.dart';
import '../core/models/recipe.dart';
import '../core/utils/formatting.dart';
import '../core/models/user_preferences.dart';
import '../core/services/recipes/ingredients.dart';
import '../core/utils/search_key.dart';
import 'generated/app_localizations.dart';

export '../core/utils/search_key.dart';

export 'generated/app_localizations.dart';

/// Use the first strong character. Numbers alone inherit the app direction.
TextDirection? contentDirection(String input) {
  if (Bidi.startsWithLtr(input)) return TextDirection.ltr;
  if (Bidi.startsWithRtl(input)) return TextDirection.rtl;
  return null;
}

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
    FreshnessStatus.expired => overdue,
    FreshnessStatus.unknown => unknown,
  };

  String remaining(InventoryItem item) {
    if (item.status == FreshnessStatus.frozen) return frozen;
    return switch (item.daysUntilExpiration) {
      null => noDate,
      < 0 => item.packageDate == null ? pastEstimate : pastLabelDate,
      0 => today,
      final n when n <= 14 => daysLeft(n),
      final n when n <= 60 => weeksLeft((n / 7).round()),
      _ => fresh,
    };
  }

  /// Keep punctuation with the language of each recipe line. Direction
  /// markers are for display only and never enter stored recipe text.
  String recipeText(String value) {
    final mixed = localeName == 'ar'
        ? Bidi.startsWithLtr(value)
        : Bidi.startsWithRtl(value);
    return mixed ? '\u2068$value\u2069' : value;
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
    _ => recipeText(recipe.title),
  };
}

extension InventoryLabels on AppLocalizations {
  String trackedDateLabel(InventoryItem item) {
    final date = item.trackedDate;
    if (date == null) return noDate;
    final source = item.packageDate == null ? estimatedFreshness : packageDate;
    return '$source · ${dateLabel(date)}';
  }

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
    FoodCategory.drinks => drinks,
    FoodCategory.other => other,
  };

  String ingredientName(String name) => switch (name.toLowerCase()) {
    'chicken breast' => foodChickenBreast,
    'avocado' => foodAvocado,
    'rice' => foodRice,
    'onion' => foodOnion,
    'garlic' => foodGarlic,
    'olive oil' => foodOliveOil,
    'salt' => foodSalt,
    'pepper' => foodPepper,
    'lime' => foodLime,
    'pasta' => foodPasta,
    'cheese' => foodCheese,
    'milk' => foodMilk,
    'eggs' => foodEggs,
    'eggplant' => foodEggplant,
    'kale' => foodKale,
    'spinach' => foodSpinach,
    'tomatoes' => foodTomatoes,
    'butter' => foodButter,
    'bread' => foodBread,
    'lemon' => foodLemon,
    'chicken thighs' => foodChickenThighs,
    'carrots' => foodCarrots,
    'greek yogurt' => foodGreekYogurt,
    'bananas' => foodBananas,
    'apples' => foodApples,
    'salmon' => foodSalmon,
    _ => name,
  };

  bool matchesFood(InventoryItem item, String query) {
    if (query.isEmpty) return true;
    // A shared shelf name must not turn milk into a match for "eggs".
    final grouped = localeName == 'en' && item.category == FoodCategory.dairy;
    final egg =
        grouped && suppliedIngredients(item.displayName).contains('eggs');
    if ([
      item.displayName,
      item.name,
      if (!egg) item.category.label,
      item.storageLocation.label,
      if (!grouped) foodCategory(item.category),
      storage(item.storageLocation),
    ].any((label) => kitchenSearchKey(label).contains(query))) {
      return true;
    }
    final requested = ingredientKey(query);
    return suppliedIngredients(item.displayName).any(
      (key) =>
          key == requested ||
          kitchenSearchKey(ingredientName(key)).contains(query),
    );
  }

  String dateLabel(DateTime date) => DateFormat.yMMMd(localeName).format(date);

  NumberFormat receiptMoney(String code) {
    final currency = code.trim().toUpperCase();
    return NumberFormat.currency(
      locale: localeName,
      name: currency,
      symbol: switch (currency) {
        'USD' => r'$',
        'EUR' => '€',
        'GBP' => '£',
        _ => currency,
      },
    );
  }

  String amountLabel(double value) {
    final number = Fmt.quantity(value, '');
    return localeName == 'es' ? number.replaceFirst('.', ',') : number;
  }

  /// Count all matching batches. Only sum identical units so a carton is
  /// never treated as a litre or a package as a fixed weight.
  String stockQuantities(Iterable<InventoryItem> batches) {
    final totals = <String, double>{};
    var hasUnknown = false;
    for (final item in batches) {
      if (!item.quantityKnown) {
        hasUnknown = true;
        continue;
      }
      totals[item.unit] = (totals[item.unit] ?? 0) + item.quantity;
    }
    return [
      for (final entry in totals.entries) quantityLabel(entry.value, entry.key),
      if (hasUnknown) unknownAmount,
    ].join(' + ');
  }

  String stockAmount(InventoryItem item) {
    return item.quantityKnown
        ? quantityLabel(item.quantity, item.unit)
        : unknownAmount;
  }

  String quantityLabel(double value, String unit) {
    final amount = amountLabel(value);
    if (unit.isEmpty) return amount;
    if (const {'g', 'kg', 'mL', 'L', 'oz', 'lb'}.contains(unit) || value == 1) {
      return '$amount ${unitName(unit)}';
    }
    if (value == 2) return twoUnits(unit);
    final arabic = localeName == 'ar';
    final few = value % 1 == 0 && value % 100 >= 3 && value % 100 <= 10;
    final label = arabic && !few ? unitName(unit) : pluralUnit(unit);
    return '$amount $label';
  }
}
