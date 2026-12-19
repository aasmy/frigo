import 'dart:ui' show Locale;

import '../../core/services/nutrition.dart';
import '../../core/utils/search_key.dart';
import '../../l10n/generated/app_localizations.dart';

enum Nutrient { energy, protein, carbs, fat }

/// One raw ingredient, one edible weight. Do not infer a serving from a unit.
class PortionQuestion {
  const PortionQuestion(this.food, this.grams, this.nutrient, this.language);

  final String food;
  final int grams;
  final Nutrient nutrient;
  final String language;

  static const _fields = {
    Nutrient.energy: [
      'calories',
      'energy',
      'kcal',
      'calorias',
      'energia',
      'سعرة',
      'سعرات',
      'السعرات',
      'كالوري',
      'حريرة',
    ],
    Nutrient.protein: [
      'protein',
      'proteina',
      'proteinas',
      'بروتين',
      'البروتين',
    ],
    Nutrient.carbs: [
      'carbs',
      'carbohydrates',
      'carbohidratos',
      'كربوهيدرات',
      'الكربوهيدرات',
    ],
    Nutrient.fat: ['fat', 'grasa', 'grasas', 'دهون', 'الدهون'],
  };
  static final _request = RegExp(
    r'^(?:(?:how many|how much|cuantas?|cuantos?|كم|قديش|شو|and|y|و) )?(' +
        _fields.values.expand((v) => v).join('|') +
        r')(?: (?:in|for|en|de|hay en|في|ب))?(?: (.*))?$',
  );
  static final _weight = RegExp(
    r'^([0-9]{1,4})\s*(?:grams?|gramos?|g|غرام|جرام|غ)(?: (?:of |de |من )?(.+))?$',
  );
  static final _again = RegExp(r'^(?:what about|how about|and|y|طيب|وكمان|و) ');
  static final _raw = RegExp(r'^raw | (?:raw|crud[oa]s?|ني|نيء|نية|نيئة)$');

  static PortionQuestion? parse(
    String input,
    PortionQuestion? previous,
    String locale,
  ) {
    final cleaned = input
        .trim()
        .replaceFirst(RegExp(r'^[¿]'), '')
        .replaceFirst(RegExp(r'[?؟.]+$'), '')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAllMapped(
          RegExp('[٠-٩]'),
          (m) => (m[0]!.codeUnitAt(0) - 0x660).toString(),
        );
    final text = kitchenSearchKey(cleaned).replaceFirst(
      RegExp(
        r'^و(?=البروتين|الدهون|الكربوهيدرات|السعرات|بروتين|دهون|كربوهيدرات|سعرات|[0-9])',
      ),
      'و ',
    );
    final query = _request.firstMatch(text);
    final language = RegExp('[ء-ي]').hasMatch(text)
        ? 'ar'
        : RegExp(
            r'\b(calorias|energia|proteinas?|carbohidratos|grasas?|cuantas?|cuantos?|gramos?|y)\b',
          ).hasMatch(text)
        ? 'es'
        : RegExp(
            r'\b(calories|energy|protein|carbs|fat|carbohydrates|how|what|and)\b',
          ).hasMatch(text)
        ? 'en'
        : previous?.language ?? (['ar', 'es'].contains(locale) ? locale : 'en');
    if (query == null && previous == null) return null;
    final nutrient = query == null
        ? previous!.nutrient
        : _fields.entries
              .firstWhere((entry) => entry.value.contains(query[1]))
              .key;
    final remainder = query == null ? text.replaceFirst(_again, '') : query[2];
    if (remainder == null) {
      return previous == null
          ? null
          : PortionQuestion(previous.food, previous.grams, nutrient, language);
    }
    final match = _weight.firstMatch(remainder);
    if (match == null) return null;
    final grams = int.parse(match[1]!);
    if (grams < 1 || grams > 5000) return null;
    final name = match[2];
    if (name == null && previous == null) return null;
    if (query == null && name != null) return null;
    // Use folded words for matching but preserve accents in the displayed name.
    var food = previous?.food ?? '';
    if (name != null) {
      final words = cleaned.split(' ');
      final start = words.length - name.split(' ').length;
      final raw = _raw.firstMatch(name);
      final first = start + (raw?.start == 0 ? 1 : 0);
      final end = words.length - (raw != null && raw.start > 0 ? 1 : 0);
      food = words.sublist(first, end).join(' ');
    }
    if (food.isEmpty || RegExp(r'[0-9]').hasMatch(food)) return null;
    return PortionQuestion(food, grams, nutrient, language);
  }

  String get unavailable =>
      lookupAppLocalizations(Locale(language)).portionUnknown;

  String? answer(Nutrition data) {
    final record = data.lookup(food);
    if (record == null || !record.raw) return null;
    final strings = lookupAppLocalizations(Locale(language));
    final (label, per100) = switch (nutrient) {
      Nutrient.energy => (strings.foodEnergy, record.energy),
      Nutrient.protein => (strings.foodProtein, record.protein),
      Nutrient.carbs => (strings.foodCarbs, record.carbs),
      Nutrient.fat => (strings.foodFat, record.fat),
    };
    // Source values have at most two decimals. Round once after scaling.
    final hundredths = ((per100 * 100).round() * grams + 50) ~/ 100;
    final value = hundredths == 0 && per100 > 0
        ? '<0.01'
        : (hundredths / 100)
              .toStringAsFixed(2)
              .replaceFirst(RegExp(r'\.?0+$'), '');
    final arabic = language == 'ar';
    final g = arabic ? 'غ' : 'g';
    final unit = nutrient == Nutrient.energy ? (arabic ? 'سعرة' : 'kcal') : g;
    final basis = record.id == data.lookup('chicken breast')?.id
        ? strings.rawChickenReference
        : strings.rawReference;
    return '$food · $grams $g\n$label ≈ $value $unit\n$basis\n\u2066USDA FDC ${record.id}\u2069';
  }
}
