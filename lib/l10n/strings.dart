import 'package:flutter/widgets.dart';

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
