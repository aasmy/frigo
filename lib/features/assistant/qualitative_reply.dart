import 'dart:ui' show Locale;

import '../../core/utils/search_key.dart';
import '../../l10n/generated/app_localizations.dart';

// Screen every remote client, including older servers. Never strip an
// amount and keep the altered instruction. Local reference answers bypass
// this screen because their numbers are computed from the food record.
final _digits = RegExp(r'[\p{N}%٪]', unicode: true);
final _marks = RegExp(r'[\p{M}\p{Cf}ـ]', unicode: true);
final _words = RegExp(r'\p{L}+', unicode: true);
final _quantity = RegExp(
  r'^(?:zero|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|'
  r'thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|'
  r'thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred|thousand|half|'
  r'quarter|third|dozen|double|twice|uno|dos|tres|cuatro|cinco|seis|siete|'
  r'ocho|nueve|diez|medi[oa]|cuarto|cien|mil|[km]?g|[mc]?l|grams?|milligrams?|'
  r'kilograms?|millilit(?:er|re)s?|lit(?:er|re)s?|ounces?|oz|pounds?|lbs?|'
  r'cups?|tbsp|tsp|(?:table|tea|dessert)spoons?|k?cal|calories?|kilocalories?|'
  r'gramos?|kilogramos?|tazas?|cucharad\w*|calorias?|libras?|onzas?|'
  r'[وفبلك]?(?:ال)?(?:صفر|واحد[هة]?|(?:ا?ث|ا?ت)ن(?:ان|ين|تين)|'
  r'ثلاث\p{L}*|تلات\p{L}*|اربع\p{L}*|خمس\p{L}*|ست[هة]?|سبع\p{L}*|'
  r'ثمان\p{L}*|تمان\p{L}*|تسع\p{L}*|عشر\p{L}*|مية|مئة|ما[ئي]ة|ميتين|مئتين|'
  r'الف|نص|نصف|ربع|ثلث|ضعف|غ|كغ|مل|غرام\p{L}*|جرام\p{L}*|كيلو\p{L}*|'
  r'سعر[اة]\p{L}*|حرير[ةات]|كالوري\p{L}*|كوب\p{L}*|اكواب|كاس\p{L}*|'
  r'ملعق\p{L}*|ملاعق|معلق[هة]\p{L}*|لتر\p{L}*|حبتين|بيضتين|تفاحتين|موزتين))$',
  unicode: true,
);

bool hasUnverifiedQuantity(String text) {
  if (_digits.hasMatch(text)) return true;
  final clean = kitchenSearchKey(text).replaceAll(_marks, '');
  return _words.allMatches(clean).any((m) => _quantity.hasMatch(m[0]!));
}

String localLookupPrompt(String question, String language) {
  final locale = RegExp('[ء-ي]').hasMatch(question) ? 'ar' : language;
  return lookupAppLocalizations(
    Locale(const {'ar', 'es'}.contains(locale) ? locale : 'en'),
  ).localFoodHelp;
}
