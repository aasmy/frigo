import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/models/user_preferences.dart';
import 'package:pantry_ai/l10n/strings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final code in ['ar', 'es', 'en']) {
    test('regional $code locales resolve all cooking preferences', () async {
      final locale = Locale(code, {'ar': 'SA', 'es': 'MX', 'en': 'GB'}[code]);
      final resolved = basicLocaleListResolution([
        locale,
      ], AppLocalizations.supportedLocales);
      final labels = await AppLocalizations.delegate.load(resolved);
      expect(labels.localeName, code);
      expect(
        DietPreference.values.map(labels.dietLabel).toSet(),
        hasLength(DietPreference.values.length),
      );
      expect(
        MaxCookingTime.values.map(labels.cookingLimit).toSet(),
        hasLength(MaxCookingTime.values.length),
      );
      expect(labels.stepOfFour(3), contains('3'));
    });
  }
  test('unsupported locales use English', () {
    expect(
      basicLocaleListResolution(const [
        Locale('de'),
      ], AppLocalizations.supportedLocales),
      const Locale('en'),
    );
  });
}
