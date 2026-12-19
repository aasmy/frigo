import 'package:flutter/widgets.dart';

import '../core/models/enums.dart';
import '../core/models/inventory_item.dart';
import '../core/models/recipe.dart';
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
