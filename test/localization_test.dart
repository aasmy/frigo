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
  test(
    'Arabic greetings and estimates handle names, dual and plural forms',
    () async {
      final ar = await AppLocalizations.delegate.load(const Locale('ar'));
      expect(ar.greeting(DateTime(2026, 12, 18, 8), 'نور'), 'صباح الخير، نور');
      expect(ar.daysLeft(1), 'بقي يوم');
      expect(ar.daysLeft(2), 'بقي يومان');
      expect(ar.daysLeft(4), contains('أيام'));
      expect(ar.daysLeft(14), contains('يومًا'));
    },
  );
  test('Spanish matches the number of missing ingredients', () async {
    final es = await AppLocalizations.delegate.load(const Locale('es'));
    expect(es.ingredientCounts(3, 1), 'Tienes 3, falta 1');
    expect(es.ingredientCounts(3, 2), 'Tienes 3, faltan 2');
  });
  test('unsupported locales use English', () {
    expect(
      basicLocaleListResolution(const [
        Locale('de'),
      ], AppLocalizations.supportedLocales),
      const Locale('en'),
    );
  });
}
