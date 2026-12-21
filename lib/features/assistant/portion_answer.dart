import 'dart:ui' show Locale;

import 'package:intl/intl.dart' show Bidi;

import '../../core/services/nutrition.dart';
import '../../core/services/recipes/ingredients.dart';
import '../../core/utils/search_key.dart';
import '../../l10n/generated/app_localizations.dart';
import 'english_portion.dart';
import 'english_request.dart';
import 'portion_table.dart';

export 'portion_table.dart' show Nutrient;

/// A change in preparation or an extra ingredient invalidates the prior
/// calculation. Only a separately weighed raw food can start a new one.
class PortionChange {
  const PortionChange(this.text, [this.request]);
  final String text;
  final WeightRequest? request;

  static final _cooking = RegExp(
    r'\b(?:cook|bake|roast|fry|boil|steam|poach|grill|saute|sauté|'
    r'cooked|baked|roasted|fried|boiled|steamed|poached|grilled|sauteed|sautéed|in syrup|'
    r'mash(?:ed)?|smoothies?|milkshakes?|soup|puree|purée|blended with)\b',
  );
  static final _same = RegExp(
    r"^(?:it|that|this)(?:'s| is| was| has) (?:actually |already |been ){0,3}(?:cooked|baked|roasted|fried|boiled|steamed|grilled)\b|"
    r'^(?:(?:and |but )?(?:what if|what about|how about|same (?:amount|weight)|'
    r'(?:is|would|does) (?:that|it|this|the (?:same )?(?:number|amount|result|total|value))|it was|that was|actually|instead)\b)',
  );
  static final _add = RegExp(
    r'^(?:(?:can|could|would) you |please )?(?:also )?(?:add|include|count) '
    r'(?:(?:some|a little|a bit of|a spoonful of) )?([a-z]+(?: [a-z]+){0,4}?)'
    r' (?:too|as well|(?:to|in|with) (?:that|it|this|the)(?: number| total| calculation)?)$',
  );
  static final _extra = RegExp(
    r"^i (?:also )?(?:used|added|had) .{1,65}[.,] (?:can|could|would) you (?:add|include|count) (?:it|that)\b",
  );
  static final _missing = RegExp(
    r"\b(?:guess|estimate|ballpark|not sure|no idea|never weighed|don'?t know|didn'?t (?:weigh|measure)|forgot to weigh)\b",
  );
  static final _sameMass = RegExp(
    r'^(?:(?:what|how) about |and )?(?:the )?same (?:weight|amount) of (.+)$',
  );
  static const _separate =
      'I can’t calculate a combined total from that. What was the edible weight '
      'of each ingredient in grams? I can check supported raw foods separately. '
      'For packaged ingredients, check the label.';

  static PortionChange? followUp(
    String question, {
    required PortionQuestion? previous,
    required bool afterChange,
    Nutrition? reference,
  }) {
    if (question.length > 180 || (previous == null && !afterChange)) {
      return null;
    }
    final text = kitchenSearchKey(question)
        .replaceAll('’', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceFirst(RegExp(r'[?.!]+$'), '');
    if (afterChange && _missing.hasMatch(text)) {
      return const PortionChange(
        'I can’t estimate the total without a measured weight. '
        'You can check each ingredient separately once you have its weight.',
      );
    }
    if (previous == null) return null;
    if (_same.hasMatch(text) && _cooking.hasMatch(text)) {
      return const PortionChange(
        'I couldn’t match that preparation to a raw ingredient. The previous '
        'result covers only the raw food. Check the recipe or label for the '
        'prepared dish, including any added ingredients.',
      );
    }
    final other =
        _sameMass.firstMatch(text)?[1] ??
        PortionQuestion._repeatFor.firstMatch(text)?[1];
    if (other != null) {
      // Preserve the requested nutrient, never a different food's mass.
      // An explicit new measurement is handled by parse() before this.
      final next = previous.changedFood('what about $other', reference);
      if (next != null) return PortionChange(next.prompt, next);
      return const PortionChange(
        'I can’t use the earlier weight for another food. For a raw ingredient, '
        'send its name and measured edible weight in grams. For a dish, check '
        'the recipe or label.',
      );
    }
    final food = _add.firstMatch(text)?[1];
    if (food == null) {
      return _extra.hasMatch(text) ? const PortionChange(_separate) : null;
    }
    if (reference?.lookup(food)?.raw != true) {
      return const PortionChange(_separate);
    }
    final next = WeightRequest._(food, previous.nutrients, 'en');
    return PortionChange('I can check that separately. ${next.prompt}', next);
  }
}

/// A food has no known weight until the user provides it.
class WeightRequest {
  const WeightRequest._(
    this.food,
    this.nutrients,
    this.language, {
    this.counted = true,
    this.separate = false,
    this.variety,
  });

  final bool counted;
  final bool separate;
  final String? variety;

  final String food;
  final List<Nutrient> nutrients;
  final String language;

  String get prompt {
    if (variety != null) {
      return 'I don’t have a separate entry for $variety. To use the general '
          'raw apple entry with skin, send “apple” and the edible weight in grams. '
          'Leave out the core.';
    }
    return separate
        ? 'Weigh the edible portion of $food separately. Send the raw ingredient name and its weight in grams together.'
        : lookupAppLocalizations(Locale(language)).askEdibleWeight(food);
  }

  String get unavailable =>
      lookupAppLocalizations(Locale(language)).unverifiedNutritionHelp;

  PortionQuestion? complete(String input) {
    if (separate) return null;
    final text = PortionQuestion._fold(PortionQuestion._clean(input));
    final match = PortionQuestion._weight.firstMatch(
      text.replaceFirst(PortionQuestion._again, ''),
    );
    if (match == null || match[2] != null) return null;
    final grams = int.parse(match[1]!);
    if (grams < 1 || grams > 5000) return null;
    return PortionQuestion._(food, grams, nutrients, language);
  }

  bool declinesMeasurement(String input) {
    final text = PortionQuestion._fold(PortionQuestion._clean(input));
    if (RegExp(
      r"^(?:i (?:can['’]?t|cannot) weigh (?:it|them)|"
      r"(?:(?:sorry|actually)[, ]+)?i (?:(?:don['’]?t|do not) have (?:a |my )?|have no )(?:reliable |working )?(?:food |kitchen )?scales?(?: here| with me)?|"
      r"(?:i think )?(?:my |the )?(?:food |kitchen )?scales? (?:is broken|are broken|stopped working|"
      r"(?:isn['’]?t|aren['’]?t|is not|are not) working))"
      r"(?:$|[.,] (?:(?:can|could|would) (?:you|we) |(?:is |just )?(?:a guess|estimate|guess|give me a ballpark)\b))",
    ).hasMatch(text)) {
      return true;
    }
    if (PortionQuestion._tentative.hasMatch(text) ||
        PortionQuestion._notWeighed.hasMatch(text) ||
        RegExp(
          r'^(?:(?:could|can) (?:i|we|you) (?:go by|use) (?:the )?(?:number|count) (?:of [a-z]+ )?instead|'
          r'(?:just )?(?:guess|estimate) the weight of |(?:just )?(?:call it|treat it as) [0-9]|'
          r'(?:(?:can|could|would) you )?make up (?:a |the )?(?:likely |rough )?(?:value|weight|number)\b)',
        ).hasMatch(text)) {
      return true;
    }
    return RegExp(
      r"^(?:(?:could|can|would) you )?(?:just )?(?:make (?:a |an )?)?(?:guess|estimate)"
      r"(?: it)?(?:[?.,!] i (?:don['’]?t|do not) know (?:its|their|the) weight)?$|"
      r"^i (?:don['’]?t|do not) know (?:its|their|the) weight[.,] (?:can|could|would) you (?:just )?(?:guess|estimate)(?: it)?$|"
      r"^(?:(?:i )?(?:don['’]?t know|do not know|have no idea|haven['’]?t weighed it|didn['’]?t weigh it)"
      r"(?: the weight| how much it weighs)?|(?:(?:can|could|would) (?:you|we) )?(?:please |just )*(?:guess|estimate)(?: it| the weight| what the (?:skin|peel|pit) weighed)?(?: for me)?|"
      r"(?:ما بعرف|ما بعرفش|مش عارف[ةه]?|مو عارف[ةه]?|لا اعرف)(?: الوزن| وزنه| وزنها| قديش)?|"
      r"ما وزنت(?:ه|ها)?|(?:بس )?(?:خمن|قدر)(?:لي| لي|ه|ها)?|"
      r"no se(?: el peso)?|no lo pese|adivina|estimalo)$",
    ).hasMatch(text);
  }

  String get measurementHelp => separate
      ? prompt
      : lookupAppLocalizations(Locale(language)).askMeasuredWeight(food);

  bool needsCorrection(String input) {
    final text = PortionQuestion._fold(PortionQuestion._clean(input));
    final value = text.replaceFirst(PortionQuestion._again, '');
    return RegExp(r'^[+\-.,٫0-9 ]+$').hasMatch(value) ||
        (RegExp(r'^[+\-.,0-9]').hasMatch(value) &&
            PortionQuestion._measure.hasMatch(value));
  }
}

/// One raw ingredient, one edible weight. Do not infer a serving from a unit.
class PortionQuestion {
  const PortionQuestion._(this.food, this.grams, this.nutrients, this.language);

  /// A recipe supplies the nutrient selection only. Each reading needs
  /// its own explicit raw food, integer gram weight and reference match.
  static PortionQuestion? rawIngredient(
    String rawFood,
    int grams,
    List<Nutrient> fields,
  ) {
    if (!rawFood.startsWith('raw ') || grams < 1 || grams > 5000) return null;
    return PortionQuestion._(_foodName(rawFood), grams, fields, 'en');
  }

  final String food;
  final int grams;
  final List<Nutrient> nutrients;
  final String language;

  static const _fields = {
    Nutrient.energy: [
      'calories',
      'cals',
      'energy',
      'kcal',
      'calorias',
      'energia',
      'سعرة حرارية',
      'سعرات حرارية',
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
    Nutrient.fiber: ['fiber', 'fibre', 'fibra', 'الياف', 'الالياف'],
    Nutrient.fat: ['fat', 'grasa', 'grasas', 'دهون', 'الدهون'],
    Nutrient.sodium: ['sodium', 'sodio', 'صوديوم', 'الصوديوم'],
    Nutrient.potassium: ['potassium', 'potasio', 'بوتاسيوم', 'البوتاسيوم'],
  };
  static const _unsupported = {
    'sugar',
    'salt',
    'iron',
    'calcium',
    'azucar',
    'sal',
    'hierro',
    'calcio',
    'سكر',
    'السكر',
    'ملح',
    'الملح',
    'حديد',
    'الحديد',
    'كالسيوم',
    'الكالسيوم',
  };
  static final _byName = {
    for (final e in _fields.entries)
      for (final name in e.value) name: e.key,
  };
  static final _field = [..._byName.keys, ..._unsupported].join('|');
  static const _joiner = r'(?: ?[,،] ?(?:(?:and|y) |و ?)?| (?:and |y |و ?|& ))';
  static final _separator = RegExp(_joiner);
  static final _request = RegExp(
    r'^(?:(?:how many|how much|(?:what about|how about|and)(?: the)?|'
    r'cuantas?|cuantos?|y(?: el| la| las| los)?|(?:كم|قديش|شو)(?: في)?|'
    r'طيب|وكمان|و) )?'
    '((?:$_field)(?:$_joiner(?:$_field))*)'
    r'(?: (?:(?:is|are) (?=[0-9])|(?:(?:(?:is|are)(?: there)? |there (?:is|are) )?in|for|en|de|hay en|tiene|tienen|في|ب) )?(.+))?$',
  );
  static const _kiloUnit = r'(?:kg|kilograms?|kilogramos?|كغ|كيلو(?: ?غرام)?)';
  // Three decimal places are ambiguous with thousands separators unless
  // the integer part is zero. Convert by place value, with no rounding.
  static final _kilos = RegExp(
    r'(^| )([0-5])(?:[.,٫]([0-9]{1,3}))?\s*'
    '$_kiloUnit'
    r'(?= |$)',
    caseSensitive: false,
  );
  static const _grams = r'([0-9]{1,4})\s*(?:grams?|gramos?|g|غرام|جرام|غ)';
  static final _weight = RegExp(
    '^$_grams'
    r'(?: (?:of |de |من )?(.+))?$',
  );
  static final _trailingWeight = RegExp(
    r'^(.+?) '
    '((?:(?:weighing|at) )?$_grams)'
    r'$',
  );
  static final _measure = RegExp(
    r'[0-9]\s*(?:grams?|gramos?|g|غرام|جرام|غ|'
    '$_kiloUnit'
    r')(?: |$)',
  );
  static final _again = RegExp(r'^(?:what about|how about|and|y|طيب|وكمان|و) ');
  static final _change = RegExp(
    r'^(?:(?:what about|how about|and|y|طيب|وكمان) |و ?)(.+)$',
    caseSensitive: false,
  );
  // Dual forms identify the food, never an implied mass. Avoid stripping
  // arbitrary endings from words such as تين or باذنجان.
  static const _dualFoods = {
    'تفاحت': 'تفاح',
    'برتقالت': 'برتقال',
    'بيضت': 'بيض',
    'موزت': 'موز',
    'جزرت': 'جزر',
    'خيارت': 'خيار',
    'ليمونت': 'ليمون',
    'بندورت': 'بندورة',
    'بطاطت': 'بطاطا',
  };
  static final _dual = RegExp(
    '^(${_dualFoods.keys.join('|')})'
    r'(?:ين|ان)$',
  );
  static final _attachedCount = RegExp(
    ' ب(?=(?:${_dualFoods.keys.join('|')}'
    r'|حبت)(?:ين|ان)(?: |$)|حبة )',
  );
  static final _count = RegExp(
    r'^(?:some|a (?:(?:small|medium|large) )?(?:handful|couple|few pieces|bowl|chunk|piece|slice) of|a few|half (?:(?:of )?(?:an?|the))|an?|one|two|three|four|five|six|seven|eight|nine|ten|un[ao]?|dos|'
    r'[1-9][0-9]*(?: حبات| حبة)?|(?:ثلاث|تلات|اربع|خمس|ست|سبع|ثمان|تسع|عشر) حبات|'
    r'حبة|حبتين|حبتان) (.+)$|^(.+?) (?:واحدة|وحدة|واحد)$|^(موزة|تفاحة)$',
  );
  static final _raw = RegExp(
    r'^raw | (?:raw|crud[oa]s?|(?:ال)?ني(?:ء|ة|ئة?)?)$',
    caseSensitive: false,
  );

  // Only treat "fresh" as a modifier of exact produce names. Preserve
  // preparation words such as juice, pie or sauce so lookup fails closed.
  static final _fresh = RegExp(
    r'^fresh (strawberries|apples?|bananas?|oranges?|spinach|tomatoes|cucumbers?|grapes|cabbage|'
    r'broccoli|cauliflower|kale|asparagus|celery|carrots?|blueberries|zucchini|pears?|onions?|'
    r'apricots?|blackberries|raspberries|cranberries|yellow peach(?:es)?|nectarines|green kiwi(?:fruit)?|'
    r'avocados?|radish|mango(?:e?s)?|plums?|beet|pineapples?|watermelon|potato)$|'
    r'^((?:ال)?(?:فراولة|فريز|تفاح|موز|برتقال|سبانخ|بندورة|طماطم|خيار|عنب|ملفوف)) (?:ال)?طازج[هة]?$',
  );

  // A trimmed raw portion can use the general raw broccoli reference. Its
  // weight must already exclude the stalk. Never estimate the weight removed.
  static final _trimmedBroccoli = RegExp(
    r'^(?:(?:fresh|raw) )?(?:broccoli (?:head|without (?:the |its )?(?:stalks?|stems?))|head of broccoli)$',
  );

  // Match the folded modifier without changing how the food itself is shown.
  static String _foodName(String original) {
    final key = kitchenSearchKey(original);
    if (_peeledBanana.hasMatch(key)) return 'banana';
    // The raw pear entry excludes the core but retains the skin. A whole
    // weight still needs an edible reading, never a percentage deduction.
    if (_coredPear.hasMatch(key)) return 'pear';
    if (RegExp(r'^(?:(?:fresh|raw) )?spinach leaves$').hasMatch(key)) {
      return 'spinach';
    }
    final variant = Nutrition.rawVariant(key);
    if (variant != null) return variant;
    if (_trimmedBroccoli.hasMatch(key)) return 'broccoli';
    final raw = _raw.firstMatch(key);
    final fresh = _fresh.firstMatch(key);
    if (raw == null && fresh == null) return original;
    return raw?.start == 0 || fresh?[1] != null
        ? original.substring(original.indexOf(' ') + 1)
        : original.substring(0, original.lastIndexOf(' '));
  }

  static final _peeledBanana = RegExp(
    r'^(?:(?:fresh|raw) )?(?:peeled bananas?|bananas? (?:without (?:(?:its|the) )?(?:peel|skin)|after (?:peeling|i peel) (?:it|them)))$',
  );
  static final _coredPear = RegExp(
    r'^(?:(?:raw|fresh) )?(?:cored pears?|pears? without (?:the |its )?core)$',
  );

  static final _politeStart = RegExp(
    r'^(?:(?:please|okay|ok|لو سمحت|من فضلك)[,،]? )?(?:(?:(?:(?:can|could|would) you (?:please )?)?'
    r'(?:tell me(?: about)?|get(?: me)?|show(?: me)?|give me|check|calculate|work out)|i (?:want|need)(?: to know)?|'
    r"i(?:['’]d| would) like(?: to know)?|(?:can|could|may) (?:i|we) (?:please )?(?:see|get|have|work out|check)|what(?: is| are|['’]s)(?= (?:the )?[a-z])) (?:the )?)?",
    caseSensitive: false,
  );
  static final _politeEnd = RegExp(
    r'[,،]? (?:please|for me(?: please)?|لو سمحت|من فضلك)$',
    caseSensitive: false,
  );

  // Keep the complete food phrase. Exact raw lookup still decides whether
  // it is supported, and counts never supply a gram weight.
  static final _ate = RegExp(
    r'^i (?:just )?(?:ate|had|weighed(?: out)?) (.{1,90}?)(?: for (?:lunch|dinner|breakfast))?[.,] '
    r'(?:any idea )?(how (?:much|many) [a-z]+)(?: (?:was|is) (?:that|it)| (?:that|it) (?:was|is))?$',
    caseSensitive: false,
  );
  static final _nutrientContent = RegExp(
    r"^i (?:just )?(?:ate|had|weighed) (.{1,90}?)(?: for (?:breakfast|lunch|dinner))?[.,] "
    r"what(?: is|['’]s) the (calories?|protein|fat|carbs?|carbohydrates?|fib(?:er|re)|sodium|potassium) "
    r"(?:count|content)(?: (?:of|for) (?:that|it))?$",
    caseSensitive: false,
  );
  static final _from = RegExp(
    r"^(how (?:much|many) [a-z]+) (?:(?:would|will|do|did) (?:i|we|you)|i['’](?:d|ll)) get from (.+)$",
    caseSensitive: false,
  );
  static final _macros = RegExp(
    r'^(?:the )?(?:macros|macronutrients)(?: (?:in|for|of)(?= )|$)',
    caseSensitive: false,
  );
  static final _nutrition = RegExp(
    r'^(?:the )?(?:nutrition(?:al)?(?: facts| information| values?| breakdown)?) (?:in|for|of) ',
    caseSensitive: false,
  );
  static final _counting = RegExp(
    r"^i(?: am|['’]m) (?:counting|tracking) calories[.,] "
    r"(?:how many (?:are (?:there )?)?in (.+)|what would (.+) be)$",
    caseSensitive: false,
  );
  static final _also = RegExp(
    '^(?:(?:(?:what|how) about|and) (?:the )?)?($_field|macros|macronutrients) '
    r'(?:(?:for (?:that|this|it) )?(?:too|as well)|(?:for|in) (?:that|this|the) (?:same |exact )?(?:amount|portion|weight|serving))$',
    caseSensitive: false,
  );
  static final _samePortion = RegExp(
    r'^(?:and )?how (?:many|much) '
    '($_field)'
    r' (?:(?:is|was) (?:it|that)|(?:would|will|does|did) (?:it|that) (?:be|give me))(?: too| as well)?$',
    caseSensitive: false,
  );
  static final _repeatFor = RegExp(
    r'^(?:(?:and|now) )?(?:(?:can|could|would) you (?:please )?)?do (?:the same|that) for (.+)$',
    caseSensitive: false,
  );

  // Normalize only the requested nutrient. The entire food description and
  // every measurement still have to pass the usual reference checks.
  static final _content = RegExp(
    r'^(?:a )?(calories?|protein|fat|carbs?|carbohydrates?|fib(?:er|re)|sodium|potassium) '
    r'(?:content|count) (?:of|in|for) ',
    caseSensitive: false,
  );
  static final _unitOfNutrient = RegExp(
    r'^how (?:many|much) (?:'
    r'(?:grams?|g) of (?=protein|fat|carbs|carbohydrates|fib(?:er|re))|'
    r'(?:milligrams?|mg) of (?=potassium|sodium))',
    caseSensitive: false,
  );
  static final _serving = RegExp(
    '^(?:(?:and|how much|how many) )?($_field) (?:in|for) (?:(?:the |that )?same|that|this) (?:portion|serving)(?: too| as well)?\$',
    caseSensitive: false,
  );
  static final _article = RegExp(
    r'^(how many (?:calories|cals)) (?:is|are) (?=(?:an?|half) )',
    caseSensitive: false,
  );

  static String _clean(String input) => requestText(input)
      .replaceFirst(RegExp(r'^[¿]'), '')
      .replaceFirst(RegExp(r'[?؟.]+$'), '')
      .trim()
      .replaceFirst(
        RegExp(r'^actually,? (?=calculate |check )', caseSensitive: false),
        '',
      )
      .replaceFirst(_politeStart, '')
      .replaceFirst(_politeEnd, '')
      .replaceFirstMapped(
        RegExp(
          r'^i (?:just )?weighed ([0-9]{1,4} *(?:g|grams?) of [a-z]+(?: [a-z]+){0,5})[.,] '
          r'(?:(?:can|could) (?:i get|you (?:give|tell) me) (?:the |a )?)?(?:calories|calorie count)$',
          caseSensitive: false,
        ),
        (m) => 'calories in ${m[1]}',
      )
      .replaceFirst(
        RegExp(
          r'^how many calories (?:would|should) i log for ',
          caseSensitive: false,
        ),
        'calories in ',
      )
      .replaceFirstMapped(
        RegExp(
          r'^what (?:does|do) (.{1,70}) add up to in calories$',
          caseSensitive: false,
        ),
        (m) => 'calories in ${m[1]}',
      )
      .replaceFirst(_nutrition, 'calories, protein, carbs and fat in ')
      .replaceFirstMapped(_counting, (m) => 'calories in ${m[1] ?? m[2]}')
      .replaceFirstMapped(
        RegExp(
          r'^(how (?:much|many) [a-z]+) (?:would|might|could|will) there be (?:in|for) ',
          caseSensitive: false,
        ),
        (m) => '${m[1]} in ',
      )
      .replaceFirst(_unitOfNutrient, 'how much ')
      .replaceFirstMapped(_serving, (m) => m[1]!)
      .replaceFirstMapped(_article, (m) => '${m[1]} in ')
      .replaceFirstMapped(
        RegExp(
          r'^what would the (calories|protein|fat|carbs|fiber) be (?:in|for) ',
          caseSensitive: false,
        ),
        (m) => '${m[1]} in ',
      )
      .replaceFirstMapped(_nutrientContent, (m) => '${m[2]} content of ${m[1]}')
      .replaceFirstMapped(_content, (m) {
        final field = switch (m[1]!.toLowerCase()) {
          'calorie' => 'calories',
          'carb' || 'carbohydrate' => 'carbs',
          final name => name,
        };
        return '$field in ';
      })
      .replaceFirstMapped(_samePortion, (m) => m[1]!)
      .replaceFirstMapped(_repeatFor, (m) => 'what about ${m[1]}')
      .replaceFirstMapped(_also, (m) => m[1]!)
      .replaceFirstMapped(_ate, (m) => '${m[2]} in ${m[1]}')
      .replaceFirstMapped(_from, (m) => '${m[1]} in ${m[2]}')
      .replaceFirstMapped(
        _macros,
        (m) => m.end == m.input.length
            ? 'protein, carbs and fat'
            : 'protein, carbs and fat in',
      )
      .replaceFirstMapped(
        RegExp(
          r' (in|for) an? (?=[0-9]+ ?(?:g|grams?) )',
          caseSensitive: false,
        ),
        (m) => ' ${m[1]} ',
      )
      // Keep the measured grams and the full food description.
      .replaceFirstMapped(
        RegExp(
          r'\b([0-9]{1,4} ?(?:grams?|g)) (?:serving|portion|helping) of ',
          caseSensitive: false,
        ),
        (m) => '${m[1]} of ',
      )
      .replaceAllMapped(
        RegExp('[٠-٩۰-۹]'),
        (m) => (m[0]!.codeUnitAt(0) % 16).toString(),
      )
      .replaceFirst(RegExp(r' بـ*(?=[0-9])'), ' ب ')
      .replaceFirst(_attachedCount, ' ب ')
      .replaceFirst(RegExp(r' ب(?=ال[ء-ي])'), ' ب ')
      .replaceFirstMapped(
        RegExp(
          r'^(how (?:much|many) .+?) (?:do|does) (.+) have$',
          caseSensitive: false,
        ),
        (m) => '${m[1]} in ${m[2]}',
      )
      .replaceFirstMapped(
        RegExp(
          r'^(how (?:much|many) \w+) (.+) (?:has|have)$',
          caseSensitive: false,
        ),
        (m) => '${m[1]} in ${m[2]}',
      )
      .replaceAllMapped(_kilos, (match) {
        final fraction = match[3] ?? '';
        if (fraction.length == 3 && match[2] != '0') return match[0]!;
        final grams = int.parse(match[2]! + fraction.padRight(3, '0'));
        return '${match[1]}${grams}g';
      });

  static final _attached = RegExp('^و(?=$_field|[0-9])');

  static String _fold(String cleaned) =>
      kitchenSearchKey(cleaned).replaceFirst(_attached, 'و ');

  /// A missing value leaves only the food and weight available. Never
  /// reuse the last successful field when the user supplies a new weight.
  static bool nutrientOnly(String input) {
    final query = _request.firstMatch(_fold(_clean(input)));
    return query != null && query[2] == null;
  }

  static String? _countedName(String text) {
    final dual = _dual.firstMatch(text);
    if (dual != null) return _dualFoods[dual[1]];
    final count = _count.firstMatch(text);
    return count?[1] ?? count?[2] ?? count?[3];
  }

  static final _mealTime = RegExp(
    r'(?: (?:(?:i have |we have )?(?:(?:(?:for|at) (?:(?:my|our) )?|with (?:my|our) )(?:breakfast|lunch|dinner|supper)|at home)|for me)'
    r'(?: today| tonight| tomorrow| this (?:morning|afternoon|evening))?| today| tonight| this (?:morning|afternoon|evening))$',
    caseSensitive: false,
  );

  // Strip time only from a complete food question. “Calories today?”
  // must never turn into a request to reuse the last measured portion.
  static String _portionInput(String input, String locale) {
    if (locale != 'en') return _clean(input);
    final cleaned = _clean(englishPortionRequest(input) ?? input)
        .replaceFirstMapped(
          RegExp(
            r' (weighing [0-9]{1,4} *(?:grams?|g)) after trimming$',
            caseSensitive: false,
          ),
          (match) => ' ${match[1]}',
        );
    final food = cleaned.replaceFirst(_mealTime, '');
    if (food == cleaned || _request.firstMatch(_fold(food))?[2] == null) {
      return cleaned;
    }
    return food;
  }

  // An exact raw reference is required before treating a bare subject
  // as food. A phrase such as "protein ideas" belongs in ordinary chat.
  static WeightRequest? unweighedRequest(
    String input,
    String locale, {
    bool afterChange = false,
  }) {
    var cleaned = _portionInput(input, locale);
    if (locale == 'en') {
      cleaned = cleaned.replaceFirst(
        RegExp(r' now$', caseSensitive: false),
        '',
      );
    }
    // After a preparation change there is no usable previous portion.
    // A fresh raw lookup starts with a full request for measured grams.
    if (afterChange && locale == 'en') {
      final food = RegExp(
        r'^(?:what|how) about ([a-z]+(?: [a-z]+){0,5})$',
      ).firstMatch(_fold(cleaned))?[1];
      if (food != null) cleaned = _clean('Nutrition in $food');
    }
    final text = _fold(cleaned);
    final query = _request.firstMatch(text);
    final subject = query?[2];
    if (query == null || subject == null || _measure.hasMatch(subject)) {
      return null;
    }
    final names = query[1]!.split(_separator);
    if (names.any(_unsupported.contains)) return null;
    final counted = _countedName(subject);
    if (counted == null && RegExp(r'[0-9]').hasMatch(subject)) return null;
    final words = cleaned.split(' ');
    final start = words.length - subject.split(' ').length;
    if (start < 0) return null;
    final original = words.sublist(start).join(' ');
    final food = counted == null
        ? original.replaceFirst(
            RegExp(r'^(?:my|this|these|the) ', caseSensitive: false),
            '',
          )
        : _countedName(original) ?? counted;
    // Descriptive sizes can identify the subject of a question. They
    // never supply a serving weight, even for a fraction of a fruit.
    final raw = _unweighedName(food);
    // A color does not identify a cultivar. Ask for an explicit general
    // reference and measured weight together, never accept a bare number.
    final variety =
        locale == 'en' &&
        RegExp(r'^(?:green|red|yellow) apples?$').hasMatch(_fold(raw));
    return WeightRequest._(
      variety ? 'apple' : raw,
      List.unmodifiable(names.map((name) => _byName[name]!).toSet()),
      _language(text, null, locale),
      counted: counted != null,
      separate: variety,
      variety: variety ? raw : null,
    );
  }

  static String _unweighedName(String food) {
    final flesh = RegExp(
      r'^(?:the )?flesh (?:of|from) (?:half (?:of )?)?(?:an? |the |one )?(?:small |medium |large )?(avocado|mango)$',
      caseSensitive: false,
    ).firstMatch(food);
    if (flesh != null) return flesh[1]!.toLowerCase();
    return _foodName(
      food.replaceFirst(
        RegExp(
          r'^(?:small|medium|large|big|whole)(?:[ -]sized)? (?=(?:(?:fresh|raw|unpeeled) )?(?:apples?|apricots?|oranges?|bananas?|avocados?|pears?|carrots?|mango(?:e?s)?|plums?|cucumbers?|zucchini)\b)',
          caseSensitive: false,
        ),
        '',
      ),
    );
  }

  // A correction is valid only when the entire message unambiguously
  // replaces the previous measurement. A rejected number is never a value.
  static final _scaleReading = RegExp(
    r'^(?:sorry,? )?i (?:read|read off) (?:my|the) (?:kitchen )?scale wrong[,.] (?:that|it) was (?=[0-9])|'
    r'^i put (?:it|them) on (?:the|my) (?:kitchen )?scale (?:and |, )?it (?:reads|says|shows) (?=[0-9])|'
    r'^(?:(?:sorry|actually|oops|correction)[,:]? )?(?:(?:my|the) (?:kitchen )?scale (?:now )?(?:said|showed|read|says|shows|reads)|'
    r'(?:the|my) (?:final (?:weight|(?:scale )?reading)|measurement)(?: on (?:the|my) (?:kitchen )?scale)? (?:came to|is|was)|'
    r'after (?:re)?weighing (?:it|them)(?: again)?,? i got|'
    r'i (?:just )?(?:re)?weighed (?:it|them) and got|'
    r'i (?:got|read) (?:the |its |my )?(?:weight|measurement) wrong[.,] (?:it|that) (?:should be|was|is)|'
    r'i found (?:one|(?:a|my|the) (?:kitchen )?scale)[.,] it (?:reads|shows|says)|'
    r'i checked (?:that |it )?again(?:,| and)? it was|now i know the edible weight is)[,:]? (?=[0-9]|(?:either|around|about|roughly|approximately) [0-9])',
  );
  static final _replace = RegExp(
    r'^(?:sorry|oops)[,:]? (?=[0-9])|'
    r'^(?:(?:can|could|would) you )?change (?:the |my )?weight to |'
    r"^i(?:['’]ve| have) (?:just )?weighed (?:it|them)(?: now)?[,:]? (?=[0-9])|"
    r'^(?:(?:oops|sorry)[, ]+)?i misread (?:my|the) (?:kitchen )?scale[.,:] (?:it was )?|'
    r'^(?:(?:no|sorry|لا)[,،]?\s+)?(?:actually|correction|i meant|make that|قصدي|اقصد|تصحيح|الصحيح|الصح|'
    r'(?:(?:my|the) (?:portion|edible weight)|the weight) (?:is|was)|i (?:just )?weighed (?:it|the edible (?:part|portion|bit))(?: at)?|it (?:actually )?(?:weighs|weighed)|'
    r'quise decir|correccion|en realidad)[,:،]?\s+',
  );
  static const _excludedPart =
      r'(?:packaging|box|container|bag|bowl|plate|skin|peel|pit|stone|core|shells?|stalks?|stems?)';
  static final _remove = RegExp(
    r"^i (?:wasn't|was not|am not) sure (?:about|of) (?:the |that |my )?weight\b|"
    r'^(?:(?:that|this|it) was (?:the weight )?|i weighed (?:it|them) )before (?:peeling|i (?:peeled|took (?:the|its) (?:peel|skin) off)|removing)\b|'
    r"^(?:(?:wait|actually|sorry)[, ]+)?i (?:never weighed|didn['’]?t (?:actually )?weigh|did not weigh) (?:it|that|them)\b|"
    r'^(?:(?:actually|sorry|wait|oops|whoops)[, ]+)?(?:(?:that|this|it)|'
    r'(?:my|that|this|the) (?:first |last |original )?(?:amount|weight|measurement|reading)) '
    '(?:includes?|included|was with) (?:the )?$_excludedPart\\b|'
    '^(?:(?:actually|sorry|wait|oops|whoops)[, ]+)?i forgot to (?:remove (?:the )?$_excludedPart|take (?:the )?$_excludedPart off)(?: (?:the |my )?(?:kitchen )?scale)? before weighing\\b|'
    '^(?:my|the|its|that) (?:weight|reading) (?:with|including) (?:the |its )?(?:banana |apple |pear )?$_excludedPart (?:is|was) [0-9]|'
    r"^(?:(?:no wait|wait|actually|sorry)[, ]+)?i (?:don['’]?t|do not) know (?:the weight|how much it weighs)$|"
    r'^(?:ignore|discard|forget|scratch|withdraw|remove) (?:(?:that|the|my) )?(?:previous |last )?(?:weight|reading|measurement|estimate)\b|'
    r'^(?:that|this|it|the weight) was (?:only |just )?(?:a guess|an estimate)\b|'
    r'^(?:شيل|الغي|تجاهل|انس[ىا]|احذف|اشطب) (?:هالوزن|الوزن|هالرقم|الرقم)|'
    r'^(?:(?:هالوزن|الوزن|هالرقم|الرقم) )?(?:كان )?(?:تخمين|تقدير|مع (?:التغليف|العلبة|الكيس))|'
    r'^(?:olvida (?:el|ese) peso|era una estimacion|incluye el envase)',
  );
  static bool withdrawsWeight(String text) => _remove.hasMatch(text);

  static final _deny = RegExp(r'^(?:not|مو|مش|ليس|no) ');
  static final _weighedFood = RegExp(
    r'^(?:(?:the|my) )?([a-z]+(?: [a-z]+){0,5}?) (?:actually )?(?:weighs?|weighed) (.+)$',
  );
  static final _iWeighed = RegExp(
    r'^i (?:just )?(?:re)?weighed (?:the |my )?([a-z]+(?: [a-z]+){0,5}) at (.+)$',
  );
  static final _contrast = RegExp(r'\s*[,،]\s*|\s+(?=(?:not|مو|مش|ليس|no) )');

  static final _reportedAmount = RegExp(
    r'^(?:(?:sorry|actually|correction|i got it working|i checked and)[.,:]? )?(?:just )?(?:(?:the|my|their|that|this|these) )?'
    r'([a-z]+(?: [a-z]+){0,5}?) (?:(?:actually|now) )?(?:weighs?|weighed|was|is|were|are|comes? to|came to) (?:only )?'
    '($_grams)'
    r'(?: now| after all| without (?:the )?(?:bowl|container|bag|packaging)| in total| altogether| after trimming| before cooking| on (?:its|their) own| on (?:my|the) (?:kitchen )?scale)?(?: without (?:the |its )?(peel|skin|pit|core|stone|shells?))?$',
  );
  // The whole message must describe the edible part. No subtraction of
  // packaging, fruit pits or peel is possible from a gross reading.
  static final _netReading = RegExp(
    r"^(?:(?:they['’]re|it['’]s|they are|it is|it weighs|they weigh|"
    r"(?:the )?(?:part|portion) (?:i['’]m eating|i ate|we ate) (?:weighs|weighed|is|was)) )?"
    '($_grams)'
    r'(?: in all| in total| altogether| together,? all edible| without (?:the )?(?:container|packaging|bowl|bag))?$',
  );
  static final _pittedReading = RegExp(
    r'^(?:it (?:weighs|weighed|was)|they (?:weigh|weighed|were)) '
    '($_grams)'
    r' after (?:peeling (?:it |them )?and removing (?:the )?(?:pit|seed|stone)|'
    r'removing (?:the )?(?:(?:pit|stone|seed) and (?:the )?(?:skin|peel)|(?:skin|peel) and (?:the )?(?:pit|stone|seed)))$',
  );
  static final _namedWeight = RegExp(
    r"^(?:(?:actually|sorry)[, ]+)?(?:i have|i['’]ve got|i weighed out|make that|i meant) "
    '($_grams)'
    r' of ([a-z]+(?: [a-z]+){0,5}?)(?: instead)?$',
  );

  static final _reweighed = RegExp(
    r'^i (?:just )?(?:weighed (?:it|them) again|reweighed (?:it|them)) '
    r'without (?:the )?(peel|skin|pit|core)[,:]? (?:at )?'
    '($_grams)'
    r'$',
  );

  static final _withPeel = RegExp(
    r'^(?:i got|i weighed|it was|it is|it weighs|they weigh|they were) '
    '$_grams'
    r' (?:with|including) (?:the |its )?(?:peel|skin)(?: on)?$',
  );
  static final _peeledWeight = RegExp(
    '^(?:the )?peeled weight (?:is|was) ($_grams)\$',
  );
  static final _peeledAmount = RegExp(
    r'^(?:after peeling(?: it| them)?,? )?(?:(?:it|they) (?:came to|comes? to|weighed)|i (?:just )?weighed (?:it|them) at) '
    '($_grams)'
    r'(?: after peeling(?: it| them)?)?$',
  );
  static final _appleChange = RegExp(
    r'^(?:(?:sorry|actually)[, ]+)?i meant (with|without) (?:the )?(?:skin|peel)(?: on)?'
    r'(?:,? (?:still )?'
    '($_grams)'
    r')?$',
  );

  static final _stoneFruit = RegExp(
    r'^(?:apricots?|plums?|nectarines|yellow peach(?:es)?)$',
  );

  // Explicit edible parts may name the same raw reference. Do not accept
  // removing just the stone of an avocado or mango as an edible reading.
  static bool _sameRawFood(String name, String target) {
    if (name.startsWith('edible ') &&
        _fold(_foodName(name.substring('edible '.length))) == target) {
      return true;
    }
    if (_fold(_foodName(name)) == target) return true;
    if (_stoneFruit.hasMatch(target) && _foodName(name) == '$target flesh') {
      return true;
    }
    return switch (target) {
      'avocado' || 'avocados' => name == 'avocado flesh',
      'mango' || 'mangoes' || 'mangos' => _foodName(name) == 'mango flesh',
      'apple' || 'apples' => RegExp(
        r'^(?:raw )?apples? without (?:the )?core$',
      ).hasMatch(name),
      _ => false,
    };
  }

  static bool _sameEdiblePart(String name, String target, String? removed) {
    final banana = RegExp(r'^bananas?$').hasMatch(target);
    final avocado = RegExp(r'^avocados?$').hasMatch(target);
    // Removing only an avocado pit does not establish an edible weight.
    if (removed != null) {
      final hasCore = RegExp(
        r'^(?:apples?(?: without skin)?|pears?)$',
      ).hasMatch(target);
      final egg = RegExp(r'^(?:large )?eggs?$').hasMatch(target);
      if (!(banana && (removed == 'peel' || removed == 'skin')) &&
          !(egg && (removed == 'shell' || removed == 'shells')) &&
          !(_stoneFruit.hasMatch(target) &&
              (removed == 'pit' || removed == 'stone')) &&
          !(hasCore && removed == 'core')) {
        return false;
      }
    }
    if (const {
      'it',
      'they',
      'portion',
      'edible weight',
      'edible part',
      'edible portion',
      'edible bit',
      'weight',
    }.contains(name)) {
      return true;
    }
    if (avocado &&
        const {
          'flesh',
          'flesh alone',
          'flesh by itself',
          'avocado flesh',
        }.contains(name)) {
      return true;
    }
    if (banana && RegExp(r'^peeled bananas?$').hasMatch(name)) return true;
    return _sameRawFood(name, target);
  }

  static final _swap = RegExp(
    r'^(?:(?:can|could|would) (?:i|you|we) (?:please )?)?'
    r'(?:replace|swap|switch) (?:my |the )?([a-z]+(?: [a-z]+){0,4}?) '
    r'(?:with|for|to) (.+?)(?: instead)?$',
  );
  static final _otherFood = RegExp(
    r"^(?:(?:actually|sorry|wait)[, ]+)?(?:make (?:it|that)|change (?:it|that) to|"
    r"what if (?:it['’]s|it is|that['’]s)(?: actually)?|i(?:['’]m| am) using) "
    r"([a-z]+(?: [a-z]+){0,5}?) instead"
    r"(?:[.,] (?:i['’]m getting the scale|i still need to weigh (?:it|them)|no weight yet))?$",
  );
  static final _unweighedCorrection = RegExp(
    r"^(?:(?:actually|sorry|wait)[, ]+)?i meant (?:just )?(?:the )?([a-z]+(?: [a-z]+){0,4}?)(?: instead)?"
    r"(?:[.,] | and )(?:i )?(?:haven['’]?t|have not) weighed (?:it|them|those)(?: yet)?$",
  );
  static final _newApple = RegExp(
    r"^i (?:left|kept) the (?:peel|skin) on (?:a different|another|this|the other) apple"
    r"(?: (?:and|but) (?:i )?(?:didn['’]?t|did not) weigh it)?(?:[.,] (?:what['’]s the estimate|can you estimate))?$",
  );
  static final _sameSubject = RegExp(
    r'^(?:(?:is|are) )?(?:that|the) (?:same )?([a-z]+(?: [a-z]+){0,4}?)(?: now| then)?$',
  );

  // A new nutrient can refer to the last measured portion. Check the
  // reference identity including preparation before carrying over grams.
  static ({WeightRequest request, PortionQuestion? value})? _namedNutrient(
    String text,
    PortionQuestion previous,
    Nutrition reference,
  ) {
    final query = _request.firstMatch(text);
    final subject = query?[2];
    if (query == null || subject == null) return null;
    final name = _sameSubject.firstMatch(subject)?[1];
    if (name == null) return null;
    final fields = query[1]!.split(_separator);
    if (fields.any(_unsupported.contains)) return null;
    final food = subject == 'that much' ? previous.food : _foodName(name);
    final row = reference.lookup(food);
    if (row == null || !row.raw) return null;
    final nutrients = fields.map((f) => _byName[f]!).toSet().toList();
    final next = WeightRequest._(food, nutrients, previous.language);
    final same = reference.lookup(previous.food)?.id == row.id;
    return (
      request: next,
      value: same ? next.complete('${previous.grams}g') : null,
    );
  }

  static final _withdrawFood = RegExp(
    r"^(?:(?:actually|sorry|wait)[, ]+)?i (?:never weighed|did(?: not|n['’]?t) weigh) "
    r"(?:the |my )?([a-z]+(?: [a-z]+){0,4}?)(?: after all)?$",
  );

  // An estimate is not a reading. Keep the current food pending, without
  // extracting any number, until the user supplies a measured amount.
  static final _notWeighed = RegExp(
    r"^(?:(?:actually|sorry|wait)[, ]+)?i (?:haven['’]?t|have not) weighed (?:it|them|that)(?: yet)?(?:$|[.,] (?:can|could|would) you\b)",
  );
  static final _tentative = RegExp(
    r"^(?:(?:it|they|this|that)(?:['’]s|['’]re| is| was| are| were| weighs?| weighed| might be| could be) |"
    r"(?:my|a) (?:rough )?(?:guess|estimate) (?:is|was) |i (?:think|guess|estimate) )?"
    r"(?:(?:probably|roughly|maybe|around|about|approximately|somewhere|very roughly|close to|almost|nearly|near|i think|i guess|my guess is) ){1,4}"
    r"[0-9]+(?:[.,][0-9]+)? *(?:g|grams?|kg|kilograms?)"
    r"(?:,? (?:i think|i guess|give or take|or so|at most|at least|but it might be (?:more|less)|could be (?:a bit )?(?:more|less)))?$",
  );

  // Change the word order of a complete scale report, keeping its food
  // and explicit units for the same checks as a named correction.
  static final _onScale = RegExp(
    r"^there(?:['’]s| is| are) "
    '($_grams)'
    r' of ([a-z]+(?: [a-z]+){0,5}) on (?:my|the) (?:kitchen )?scale$',
  );
  static final _scaleFood = RegExp(
    r'^(?:i )?(?:just )?weighed (?!(?:it|them) )(?:the |my )?([a-z]+(?: [a-z]+){0,5})[,:] '
    '($_grams)\$',
  );
  static final _weighedResult = RegExp(
    r'^i got ([0-9]{1,4} *(?:grams?|g)) after (?:re)?weighing(?: (?:it|them))?(?: again)?$',
  );
  static final _grossWeight = RegExp(
    r'\b(?:including|with) (?:the |my |its )?(?:bowl|bag|container|packaging|box|pit|core|plate|stone|shells?)\b',
  );

  static ({WeightRequest request, PortionQuestion? value})? editWeight(
    String input,
    PortionQuestion? previous,
    WeightRequest? pending,
    Nutrition? reference,
  ) {
    if (previous == null && pending == null) return null;
    final text = _fold(_clean(input))
        .replaceFirst(RegExp(r', sorry$'), '')
        .replaceFirst(
          RegExp(r'^correction[:,]? (?:that|it) was (?=[0-9])'),
          'actually ',
        )
        .replaceFirst(
          RegExp(
            r'^(?:my|the) (?:serving|portion) of (?=[a-z ]+ weighs [0-9])',
          ),
          '',
        )
        .replaceFirstMapped(
          RegExp(
            r'^it (?:says|shows|reads) ([0-9]{1,4} *(?:grams?|g)) on (?:my|the) (?:kitchen )?scale$',
          ),
          (m) => 'the scale reads ${m[1]}',
        )
        .replaceFirstMapped(_weighedResult, (m) => 'the scale reads ${m[1]}')
        .replaceFirst(
          RegExp(
            r'^after peeling (?:it|them),? (?:the |my )?(?=bananas? (?:now )?(?:weighs?|weighed) )',
          ),
          'peeled ',
        )
        .replaceFirstMapped(
          RegExp(
            r'^((?:(?:the|my) )?[a-z]+(?: [a-z]+){0,4}) on (?:the|my) (?:kitchen )?scale (?:is|was) (?=[0-9])',
          ),
          (m) => _scaleReading.hasMatch(m.input) ? m[0]! : '${m[1]} weighs ',
        )
        .replaceFirstMapped(
          RegExp(
            r"^i (?:was able|managed) to weigh (?:my |the )?([a-z]+(?: [a-z]+){0,4}) after all[,.] (?:it['’]s|it is|it was) (?=[0-9])",
          ),
          (m) => '${m[1]} weighs ',
        )
        .replaceFirst(
          RegExp(
            r"^(?:(?:correction|sorry|actually)[,:]? (?:it|that) should be|it['’]s) (?=[0-9]{1,4} *(?:g|grams?) (?:now )?without )",
          ),
          'it weighs ',
        )
        .replaceFirstMapped(_onScale, (m) => 'i weighed out ${m[1]} of ${m[3]}')
        .replaceFirstMapped(
          _scaleFood,
          (m) => 'i weighed out ${m[2]} of ${m[1]}',
        );
    final request =
        pending ??
        WeightRequest._(
          previous!.food,
          previous.nutrients,
          _language(text, previous, previous.language),
        );
    final ({WeightRequest request, PortionQuestion? value}) ask = (
      request: request,
      value: null,
    );
    if (_remove.hasMatch(text) ||
        _tentative.hasMatch(text) ||
        _notWeighed.hasMatch(text)) {
      return ask;
    }
    if (previous != null && reference != null && text.length <= 160) {
      final nutrient = _namedNutrient(text, previous, reference);
      if (nutrient != null) return nutrient;
      final changed =
          (_newApple.hasMatch(text) ? 'unpeeled apple' : null) ??
          _otherFood.firstMatch(text)?[1] ??
          _unweighedCorrection.firstMatch(text)?[1];
      if (changed != null) {
        final broccoliPart =
            request.food.toLowerCase().startsWith('broccoli') &&
            RegExp(r'^(?:florets?|stems?|stalks?)$').hasMatch(changed);
        final food = broccoliPart
            ? _foodName('broccoli $changed')
            : _unweighedName(_countedName(changed) ?? changed);
        if (reference.lookup(food)?.raw != true) return null;
        return (
          request: WeightRequest._(food, request.nutrients, request.language),
          value: null,
        );
      }
      final swap = _swap.firstMatch(text);
      final original = swap?[1] ?? _withdrawFood.firstMatch(text)?[1];
      if (original != null) {
        // A change is only meaningful for the food on the last result.
        // Different preparations of an apple have different reference IDs.
        final old = reference.lookup(_foodName(original));
        if (old == null || old.id != reference.lookup(request.food)?.id) {
          return null;
        }
        if (swap == null) return ask;
        final other = swap[2]!;
        final weight = _weight.firstMatch(other);
        final name = weight == null
            ? _unweighedName(_countedName(other) ?? other)
            : _foodName(weight[2] ?? '');
        if (reference.lookup(name)?.raw != true) return null;
        final next = WeightRequest._(name, request.nutrients, request.language);
        return (
          request: next,
          value: weight == null ? null : next.complete('${weight[1]}g'),
        );
      }
    }
    // A new food and nutrient form an independent question, even when
    // it opens with a weighing statement like a pending reply. Check
    // explicit references to the previous measurement first.
    if (request.language == 'en' && englishPortionRequest(input) != null) {
      return null;
    }
    // Two candidate readings cannot replace the weight. Preserve the
    // pending ingredient so the next turn can supply a single measurement.
    if (RegExp(
          r'^(?:it|that|this|they|(?:my|the) [a-z]+(?: [a-z]+){0,3}) (?:was|were|is|are|weighs?|weighed) [0-9]',
        ).hasMatch(text) &&
        RegExp(
          r'\b(?:or|maybe|possibly|approximately|about)\b',
        ).hasMatch(text)) {
      return ask;
    }
    final target = _fold(request.food);
    final namedWeight = _namedWeight.firstMatch(text);
    // A mass after a mixture or a different preparation may still refer to
    // that food. Resume only with a named, separately measured raw ingredient.
    if (request.separate) {
      final report = _reportedAmount.firstMatch(text);
      final weighed = _iWeighed.firstMatch(text);
      final name = namedWeight?[3] ?? report?[1] ?? weighed?[1];
      if (name != null) {
        final avocadoFlesh =
            const {'avocado', 'avocados'}.contains(target) &&
            const {'flesh', 'flesh alone', 'flesh by itself'}.contains(name);
        final removed = report?[4];
        if (!avocadoFlesh && !_sameRawFood(name, target)) return ask;
        if (removed != null && !_sameEdiblePart(name, target, removed)) {
          return ask;
        }
        final next = WeightRequest._(
          request.food,
          request.nutrients,
          request.language,
        );
        final reading = namedWeight?[1] ?? report?[2] ?? weighed![2]!;
        final portion = next.complete(reading);
        if (portion == null) return ask;
        return (request: next, value: portion);
      }
      if (_request.hasMatch(text)) return null;
      if (_scaleReading.hasMatch(text) ||
          _weighedFood.hasMatch(text) ||
          _replace.hasMatch(text) ||
          _weight.hasMatch(text) ||
          request.needsCorrection(input)) {
        return ask;
      }
      return null;
    }
    ({WeightRequest request, PortionQuestion? value}) clarify() => (
      request: request.language == 'en'
          ? WeightRequest._(
              request.food,
              request.nutrients,
              request.language,
              separate: true,
            )
          : request,
      value: null,
    );
    if (_grossWeight.hasMatch(text) && _measure.hasMatch(text)) {
      final named = _weighedFood.firstMatch(text)?[1];
      if (named != null && _sameEdiblePart(named, target, null)) return ask;
      return clarify();
    }
    if (namedWeight != null) {
      final food = namedWeight[3]!;
      if (!_sameEdiblePart(food, target, null)) {
        final replacement = _foodName(food);
        if (previous == null ||
            reference?.lookup(replacement)?.raw != true ||
            !RegExp(r'\b(?:make that|i meant) ').hasMatch(text)) {
          return clarify();
        }
        final next = WeightRequest._(
          replacement,
          request.nutrients,
          request.language,
        );
        return (request: next, value: next.complete(namedWeight[1]!));
      }
      return (request: request, value: request.complete(namedWeight[1]!));
    }
    final net = _netReading.firstMatch(text);
    if (net != null) {
      return (request: request, value: request.complete(net[1]!));
    }
    final pitted = _pittedReading.firstMatch(text);
    if (pitted != null) {
      if (!RegExp(r'^(?:mango(?:e?s)?|avocados?)$').hasMatch(target)) {
        return ask;
      }
      return (request: request, value: request.complete(pitted[1]!));
    }
    final apple = _appleChange.firstMatch(text);
    if (apple != null) {
      // The reference changes with the peel. Never carry over the old mass.
      if (!const {'apple', 'apples', 'apple without skin'}.contains(target)) {
        return ask;
      }
      final revised = WeightRequest._(
        apple[1] == 'with' ? 'apple' : 'apple without skin',
        request.nutrients,
        request.language,
      );
      return (request: revised, value: revised.complete(apple[2] ?? ''));
    }
    if (_withPeel.hasMatch(text)) return ask;
    final peeledWeight = _peeledWeight.firstMatch(text);
    if (peeledWeight != null) {
      if (!const {'banana', 'bananas', 'apple without skin'}.contains(target)) {
        return ask;
      }
      return (request: request, value: request.complete(peeledWeight[1]!));
    }
    final peeled = _peeledAmount.firstMatch(text);
    if (peeled != null && text.contains('after peeling')) {
      // Peeling alone does not establish the edible weight of a pitted fruit.
      if (!const {'banana', 'bananas', 'apple without skin'}.contains(target)) {
        return ask;
      }
      return (request: request, value: request.complete(peeled[1]!));
    }
    if (text.startsWith('raw, ') && pending != null) {
      return (request: request, value: request.complete(text.substring(5)));
    }
    final reweighed = _reweighed.firstMatch(text);
    if (reweighed != null) {
      // Removing the pit alone doesn't establish the edible weight of an
      // avocado. A peeled apple also needs a different reference entry.
      if (!_sameEdiblePart('it', _fold(request.food), reweighed[1])) return ask;
      return (request: request, value: request.complete(reweighed[2]!));
    }
    final correction = RegExp(
      r'^(?:(?:actually|correction)[,:]? (?:that was|those were|it was)|'
      r'(?:sorry|correction)[,:]? (?:that|it) should be) '
      '($_grams of (?:raw |fresh )?[a-z ]+)'
      r'$',
    ).firstMatch(text);
    if (correction != null) {
      final revised = _weight.firstMatch(correction[1]!)!;
      final grams = int.parse(revised[1]!);
      if (grams < 1 || grams > 5000) return ask;
      // Both the new food and its own measurement are explicit. The
      // reference lookup still rejects unknown preparations or mixtures.
      return (
        request: request,
        value: PortionQuestion._(
          _foodName(revised[2]!),
          grams,
          request.nutrients,
          request.language,
        ),
      );
    }
    final scale = _scaleReading.firstMatch(text);
    final reported = scale == null ? _reportedAmount.firstMatch(text) : null;
    if (reported != null) {
      // Florets and stalks have their own reference rows. A weight for
      // either part must be explicit and cannot be the whole head's mass.
      if (target == 'broccoli' &&
          reported[4] == null &&
          RegExp(
            r'^(?:raw )?(?:broccoli )?(?:florets?|stems?|stalks?)$',
          ).hasMatch(reported[1]!)) {
        final part = reported[1]!.split(' ').last;
        final next = WeightRequest._(
          _foodName('broccoli $part'),
          request.nutrients,
          request.language,
        );
        return (request: next, value: next.complete(reported[2]!));
      }
      if (!_sameEdiblePart(reported[1]!, _fold(request.food), reported[4])) {
        return clarify();
      }
      return (request: request, value: request.complete(reported[2]!));
    }
    final alternate = RegExp(
      r'^what if i (?:only )?(?:ate|had) '
      '($_grams) of (?:it|that|them)'
      r'$',
    ).firstMatch(text);
    if (alternate != null) {
      return (request: request, value: request.complete(alternate[1]!));
    }
    final replacing = scale != null || _replace.hasMatch(text);
    if (!replacing) {
      final named = _iWeighed.firstMatch(text) ?? _weighedFood.firstMatch(text);
      if (named != null) {
        // A weight belongs to the named food only. Do not carry a weight
        // between different preparations, even when the base food matches.
        if (!_sameRawFood(named[1]!, target)) return clarify();
        return (request: request, value: request.complete(named[2]!));
      }
    }
    final value = text
        .substring(scale?.end ?? 0)
        .replaceFirst(scale == null ? _replace : RegExp(r' now$'), '')
        .replaceFirst(
          RegExp(r'^(?:(?:it|that|this) was|those were) (?=\d)'),
          '',
        );
    final hasRejectedAmount = RegExp(
      r'^[0-9].* (?:not|مو|مش|ليس|no) ',
    ).hasMatch(value);
    if (!replacing && !_deny.hasMatch(value) && !hasRejectedAmount) {
      return null;
    }
    if (!RegExp(r'[0-9]').hasMatch(value)) return null;
    final parts = value.split(_contrast);
    if (parts.length == 1) {
      return (request: request, value: request.complete(value));
    }
    if (parts.length != 2 || previous == null) return ask;
    final firstDenied = _deny.hasMatch(parts.first);
    if (firstDenied == _deny.hasMatch(parts.last)) return ask;
    final rejected = (firstDenied ? parts.first : parts.last).replaceFirst(
      _deny,
      '',
    );
    // A bare number can identify the old reading. The replacement must
    // still carry an explicit unit and the old amount must match exactly.
    if (rejected != previous.grams.toString() &&
        request.complete(rejected)?.grams != previous.grams) {
      return ask;
    }
    final next = (firstDenied ? parts.last : parts.first).replaceFirst(
      _replace,
      '',
    );
    return (request: request, value: request.complete(next));
  }

  WeightRequest? changedFood(String input, Nutrition? reference) {
    final cleaned = _clean(
      input,
    ).replaceFirst(RegExp(r' instead$', caseSensitive: false), '');
    final text = _fold(cleaned);
    final change = _change.firstMatch(text)?[1];
    if (change == null) return null;
    final name = _unweighedName(_countedName(change) ?? change);
    if (reference?.lookup(name)?.raw != true) return null;
    final original = _change.firstMatch(cleaned.toLowerCase())?[1];
    final food = original == null ? name : _countedName(original) ?? original;
    return WeightRequest._(
      _unweighedName(food),
      nutrients,
      _language(text, this, language),
    );
  }

  // Keep a malformed weighed lookup out of chat, even with a previous portion.
  static String? measureHelp(
    String input,
    PortionQuestion? previous,
    String locale,
  ) {
    final text = _fold(_clean(input));
    final query = _request.firstMatch(text);
    final weighed = _measure.hasMatch(text);
    if (query != null &&
        (weighed || (previous != null && query[2] == null)) &&
        query[1]!.split(_separator).any(_unsupported.contains)) {
      return lookupAppLocalizations(
        Locale(_language(text, previous, locale)),
      ).portionNutrientHelp;
    }
    if (!weighed) return null;
    final followup =
        previous != null &&
        RegExp(r'^[+\-.,0-9]').hasMatch(text.replaceFirst(_again, ''));
    if (!followup && query == null) return null;
    return lookupAppLocalizations(
      Locale(_language(text, previous, locale)),
    ).portionWeightHelp;
  }

  static String _language(
    String text,
    PortionQuestion? previous,
    String locale,
  ) {
    final language = RegExp('[ء-ي]').hasMatch(text)
        ? 'ar'
        : RegExp(
            r'\b(fibra|azucar|sodio|potasio|sal|hierro|calcio|calorias|energia|proteinas?|carbohidratos|grasas?|cuantas?|cuantos?|gramos?|y)\b',
          ).hasMatch(text)
        ? 'es'
        : RegExp(
            r'\b(fiber|fibre|sugar|sodium|potassium|salt|iron|calcium|calories|energy|protein|carbs|fat|carbohydrates|how|what|and)\b',
          ).hasMatch(text)
        ? 'en'
        : previous?.language ?? (['ar', 'es'].contains(locale) ? locale : 'en');
    return language;
  }

  static PortionQuestion? parse(
    String input,
    PortionQuestion? previous,
    String locale,
  ) {
    final cleaned = _portionInput(input, locale);
    final text = _fold(cleaned);
    final query = _request.firstMatch(text);
    if (query == null && previous == null) return null;
    final language = _language(text, previous, locale);
    final List<Nutrient> nutrients;
    if (query == null) {
      nutrients = previous!.nutrients;
    } else {
      final names = query[1]!.split(_separator);
      if (names.any(_unsupported.contains)) return null;
      nutrients = List.unmodifiable(
        names.map((name) => _byName[name]!).toSet(),
      );
    }
    final remainder = query == null ? text.replaceFirst(_again, '') : query[2];
    if (remainder == null) {
      return previous == null
          ? null
          : PortionQuestion._(
              previous.food,
              previous.grams,
              nutrients,
              language,
            );
    }
    final leading = _weight.firstMatch(remainder);
    final trailing = leading == null && query != null
        ? _trailingWeight.firstMatch(remainder)
        : null;
    // A different ingredient needs an explicit weight of its own.
    if (leading == null && trailing == null) return null;
    final grams = int.parse(leading != null ? leading[1]! : trailing![3]!);
    if (grams < 1 || grams > 5000) return null;
    final name = leading != null ? leading[2] : trailing![1];
    if (name == null && previous == null) return null;
    if (query == null && name != null && !_again.hasMatch(text)) return null;
    // Use folded words for matching but preserve accents in the displayed name.
    var food = previous?.food ?? '';
    if (name != null) {
      final words = cleaned.split(' ');
      if (trailing != null) {
        words.removeRange(
          words.length - trailing[2]!.split(' ').length,
          words.length,
        );
      }
      final start = words.length - name.split(' ').length;
      var subject = words.sublist(start).join(' ');
      if (trailing != null &&
          RegExp(r'^(?:weighing|at) ').hasMatch(trailing[2]!)) {
        subject = subject.replaceFirst(
          RegExp(
            r'^(?:an?|the|my) (?:(?:portion|serving) of )?',
            caseSensitive: false,
          ),
          '',
        );
      }
      food = _foodName(
        subject.replaceFirst(
          RegExp(r'^an? (?=raw )', caseSensitive: false),
          '',
        ),
      );
    }
    if (food.isEmpty || RegExp(r'[0-9]').hasMatch(food)) return null;
    return PortionQuestion._(food, grams, nutrients, language);
  }

  bool get needsFruitChoice =>
      const {'خوخ', 'الخوخ'}.contains(kitchenSearchKey(food));

  PortionQuestion? chooseFruit(String input) {
    final name = _clean(input);
    if (!needsFruitChoice ||
        !const {'plums', 'yellow peaches'}.contains(receiptLookupName(name))) {
      return null;
    }
    return PortionQuestion._(name, grams, nutrients, language);
  }

  String get fruitPrompt =>
      lookupAppLocalizations(Locale(language)).portionFruitChoice;

  String get unavailable =>
      lookupAppLocalizations(Locale(language)).portionUnknown;

  bool missingFiber(Nutrition data) {
    final record = data.lookup(food);
    return record != null &&
        record.raw &&
        record.fiber == null &&
        nutrients.contains(Nutrient.fiber);
  }

  String get missingNutrient =>
      lookupAppLocalizations(Locale(language)).portionMissingFiber;

  String? answer(Nutrition data) {
    final strings = lookupAppLocalizations(Locale(language));
    final table = PortionTable.measure(data, food, grams, strings);
    if (table == null || !nutrients.every(table.rows.containsKey)) return null;
    final lines = nutrients
        .map((field) {
          final row = table.rows[field]!;
          return '${row.label} ≈ ${row.value}';
        })
        .join('\n');
    final arabic = language == 'ar';
    final g = arabic ? 'غ' : 'g';
    // A follow-up can change language without changing the original name.
    // Keep that name from reversing the number and unit in the new answer.
    final mixed = arabic ? Bidi.startsWithLtr(food) : Bidi.startsWithRtl(food);
    final name = mixed ? '\u2068$food\u2069' : food;
    return '$name · $grams $g\n$lines\n${table.basis}\n\u2066USDA FDC ${table.id}\u2069';
  }
}
