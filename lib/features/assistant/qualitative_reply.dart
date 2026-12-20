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

// Match food duals explicitly. A suffix rule would also block words such
// as تين and باذنجان. Test the same cases against both response paths.
final _portions = RegExp(
  r'^(?:[وفبلك]?(?:ال)?(?:(?:رغيف|شريحت|فص|حبت|قطعت|ورقت|بيضت|تفاحت|ليمونت|'
  r'برتقالت|موزت|جزرت|بصلت|خيارت|فنجان|كيس|علبت|زجاجت|ملعقت|حفنت|رشت|مغرفت|'
  r'حزمت|صحن|طبق|عبوت|كاست|حصت|ثمرت|خبزت|بندورت|بطاطت|دقيقت|ساعت)(?:ان|ين)|'
  r'حفنة|رشة|مغرفة|فنجان|قبضة|مقدار|اثنتان|اثنتين|تنتين|اتنين|ثنتين|وحدتين|'
  r'ميتان|مئتان)|handfuls?|spoonfuls?|ladlefuls?|pinch(?:es)?|scoops?|couple|'
  r'halves|quarters|thirds|dozens|pairs|tablespoonfuls?|teaspoonfuls?)$',
);
final _singular = RegExp(
  r'\b(?:pair of|an? (?:small |large |medium |whole |ripe |heaped |level )?(?:loaf|'
  r'slice|piece|bag|jar|packet|bottle|ladle|mug|dash|sprig|clove|bunch|stick|'
  r'head|can|tin|serving|portion|sachet|carrot|lemon|orange|onion|egg|banana|'
  r'potato|apple|tomato|cucumber|avocado|pear|lime|pepper|mango|zucchini|pumpkin))\b',
);

bool hasUnverifiedQuantity(String text) {
  if (_digits.hasMatch(text)) return true;
  final clean = kitchenSearchKey(text).replaceAll(_marks, '');
  final words = _words.allMatches(clean).map((m) => m[0]!);
  return words.any(
        (word) => _quantity.hasMatch(word) || _portions.hasMatch(word),
      ) ||
      _singular.hasMatch(words.join(' '));
}

AppLocalizations _strings(String question, String language) {
  final locale = RegExp('[ء-ي]').hasMatch(question) ? 'ar' : language;
  return lookupAppLocalizations(
    Locale(const {'ar', 'es'}.contains(locale) ? locale : 'en'),
  );
}

// These requests cannot be answered by weighing a raw ingredient. Keep them
// private and distinguish the requested measurement from a nutrition lookup.
final _temperature = RegExp(
  r'\b(?:what (?:oven )?temperature|which temperature|how hot|what heat|how many degrees|oven setting|oven temperature|temperature (?:should|for|to))\b|حرارة الفرن|كم درجة|شو (?:درجة )?الحرارة|درجة حرارة',
);
final _duration = RegExp(
  r'\b(?:how long|how much time|how many (?:hours|minutes|seconds)|cooking time|baking time)\b|'
  r'كم (?:دقيق|ساعة|ثاني)|قديش (?:من )?(?:وقت|دقيق|ساعة)|مدة (?:ال)?(?:طبخ|طهي|خبز|شوي|سلق)',
);
final _yield = RegExp(
  r'\bhow many (?:servings|portions|people|plates|guests|adults)\b|'
  r'\b(?:enough for|serves?|feeds?) (?:a (?:group|family) of |all )?(?:\d+|one|two|three|four|five|six|seven|eight|nine|ten|everyone)\b|'
  r'\b(?:for|makes?|yields?) (?:\d+|one|two|three|four|five|six|seven|eight|nine|ten) (?:servings?|portions?|people|adults?|guests?)\b|'
  r'\b(?:how many (?:will|does) (?:this|it|that)|(?:will|would|does|can) (?:this|it|that)(?: recipe| dish| meal)?) (?:feed|serve)\b|'
  r'(?:كم|قديش) (?:حصة|حصص|شخص)',
);
final _amount = RegExp(
  r'\b(?:exact|precise|measured) (?:ingredient )?(?:quantities|measurements|amounts?|weights?)\b|'
  r'\b(?:ingredient (?:measurements|quantities|amounts|weights)|scaled recipe|'
  r'quantities in (?:grams|cups|ounces)|(?:all|include|with|give me) (?:the )?measurements)\b|'
  r'\bhow (?:much|many) .{1,50} (?:(?:will|would) (?:i|we) need|(?:is|are) (?:needed|required)|per (?:portion|serving))\b|'
  r'\bhow many (?:grams|cups|spoons|teaspoons|tablespoons|ounces|milliliters)\b|'
  r'\bhow (?:much|many) .{1,50} (?:should (?:i|we)|do (?:i|we) need|does (?:this|it|that)(?: dish| recipe| meal)? (?:need|use)|to add|to use)\b|'
  r'\b(?:double|halve|triple|scale) (?:all of |all )?(?:the |these |those )?(?:quantities|amounts|ingredients|recipe)\b|'
  r'(?:كم|قديش) (?:غرام|جرام|كوب|ملعق|معلق|كاسة)',
);
final _foodWeight = RegExp(
  r'\b(?:how much (?:does|do) .{1,55} weigh|(?:edible |net )?weight of)\b|'
  r'(?:كم|قديش|بدي|شو) (?:هو )?(?:ال)?وزن',
);
final _nutrition = RegExp(
  r'\b(?:calories?|protein|fat|carbs?|carbohydrates?|fib(?:er|re)|sodium|potassium|nutrition)\b|'
  r'سعر(?:ات|ة)|بروتين|دهون|كربوهيدرات|الياف|صوديوم',
);

// Keep the selected dish open only for a serving or ingredient question.
({String text, bool keepRecipe})? cookingMeasurementHelp(
  String question,
  String language,
) {
  final text = kitchenSearchKey(question);
  final strings = _strings(question, language);
  if (_temperature.hasMatch(text)) {
    return (text: strings.cookingTemperatureHelp, keepRecipe: false);
  }
  if (_duration.hasMatch(text)) {
    return (text: strings.cookingTimeHelp, keepRecipe: false);
  }
  if (_nutrition.hasMatch(text)) return null;
  if (_foodWeight.hasMatch(text)) {
    return (text: strings.edibleWeightHelp, keepRecipe: false);
  }
  if (_amount.hasMatch(text)) {
    return (text: strings.cookingAmountHelp, keepRecipe: true);
  }
  if (_yield.hasMatch(text)) {
    return (text: strings.cookingYieldHelp, keepRecipe: true);
  }
  return null;
}

String localLookupPrompt(String question, String language) {
  final strings = _strings(question, language);
  return _nutrition.hasMatch(kitchenSearchKey(question))
      ? strings.unverifiedNutritionHelp
      : strings.localFoodHelp;
}
