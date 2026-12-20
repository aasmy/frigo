import 'dart:ui' show Locale;

import '../../l10n/generated/app_localizations.dart';
import 'english_request.dart';
import 'portion_answer.dart';

/// Explain the reading to send. Never deduct a guessed container or peel
/// weight, or interpret a question about a scale as a new measurement.
class WeighingHelp {
  const WeighingHelp(this.text, [this.request]);

  final String text;
  final WeightRequest? request;

  static const _vessel = r'(?:bowl|plate|container|dish)';
  static const _field =
      r'(?:nutrition|calories|energy|protein|carbs|fat|fiber|fibre|sodium)';
  static final _tare = RegExp(
    r'^(?:(?:do|should) i (?:zero|tare) (?:my|the) (?:kitchen )?scale'
    '(?: (?:first|with (?:the |an? )?(?:empty )?$_vessel on it))?|'
    '(?:do|should) i weigh (?:it|them) in (?:the |a )?$_vessel or (?:do|should) i tare it first|'
    'how (?:do|should) i weigh (?:it|them|(?:a |the )?(?:raw )?(?:food|ingredient)) without (?:counting|including) (?:the |my )?$_vessel|'
    r'(?:(?:do|should) (?:you|i)|does (?:your|the) (?:calorie|nutrition) calculation) '
    '(?:count|include) (?:the weight of )?(?:the |my |an? )?(?:empty )?$_vessel'
    '(?: on the scale| when calculating $_field)?)\$',
  );
  static final _stone = RegExp(
    r"^(?:i(?:'m| am) weighing (?:a |an |my |the )?(mango|avocado)[.,] )?"
    r'(?:do|should) i (?:leave|weigh|include|count) '
    r'(?:(?:a |an |the |my )?(mango|avocado) with )?(?:the |its )?(stone|pit|skin|peel|seed)'
    '(?: in| on)?(?: for (?:the )?($_field))?\$',
  );
  static final _egg = RegExp(
    '^(?:(?:do|should) i (?:include|weigh|count) (?:the )?shells? when weighing (?:an |the |my )?(?:raw )?eggs? for ($_field)|'
    '(?:my|our) (?:kitchen )?inventory counts eggs in pieces[.,] what (?:should|do) i weigh to (?:see|check) their ($_field))\$',
  );
  static final _part = RegExp(
    r'^(?:(?:does (?:it|that|this)|(?:do|should) i) (?:count|include)|what about) (?:the |its )?(stone|pit|skin|peel|seed|shells?)$',
  );
  static final _method = RegExp(
    '^how (?:do|would) you (?:calculate|work out|figure out) (?:the )?$_field'
    r"(?: per serving)? from (?:the |my |a |its )?(?:food's |edible |raw )?weight$",
  );
  static final _unavailable = RegExp(
    r"^(?:(?:the|my) recipe (?:uses|calls for) (?:raw )?[a-z ]{2,34}[.,] )?"
    r"(?:(?:can|could) you (?:check|calculate|work out)(?: how much)?|what(?:'s| is)|how much|show me) (?:the )?"
    r"(?:potassium|magnesium|vitamin [a-z]|zinc|cholesterol)(?: content)? (?:is )?(?:for|in|of) .+$",
  );
  static final _prepared = RegExp(
    r"^(?:i (?:need|want)|what about|what(?:'s| is)|show me|how much|how many) (?:the )?"
    '(?:calorie|$_field)(?: value| content| count)? (?:for|in|of) (?:a portion of )?(?:plain )?'
    r'(?:cooked|fried|boiled|baked|roasted|steamed) [a-z]+(?: [a-z]+){0,3}$',
  );

  static WeighingHelp? parse(String question, WeightRequest? pending) {
    if (question.length > 200) return null;
    final text = englishRequest(question);
    if (_tare.hasMatch(text)) {
      const instructions =
          'Put the empty bowl or plate on the scale and press tare to zero it. '
          'Then weigh just the edible food in grams.';
      return pending == null
          ? const WeighingHelp(instructions)
          : WeighingHelp('$instructions\n\n${pending.prompt}', pending);
    }
    if (_method.hasMatch(text)) {
      return const WeighingHelp(
        'I scale the USDA value for the raw ingredient to the edible weight you give me in grams. '
        'For a serving, weigh just the part you plan to eat.',
      );
    }
    if (_unavailable.hasMatch(text) || _prepared.hasMatch(text)) {
      final strings = lookupAppLocalizations(const Locale('en'));
      return WeighingHelp(
        _unavailable.hasMatch(text)
            ? strings.portionNutrientHelp
            : strings.unverifiedNutritionHelp,
      );
    }
    final egg = _egg.firstMatch(text);
    final fruit = _stone.firstMatch(text);
    final part = _part.firstMatch(text)?[1] ?? fruit?[3];
    if (egg == null && part == null) return null;
    if (fruit?[1] != null && fruit?[2] != null) return null;
    final named = egg != null ? 'egg' : fruit?[1] ?? fruit?[2];
    final food = named ?? pending?.food.toLowerCase();
    final isEgg = const {'egg', 'eggs', 'large eggs'}.contains(food);
    final isFruit = const {
      'avocado',
      'avocados',
      'mango',
      'mangoes',
      'mangos',
    }.contains(food);
    if (!isFruit && !isEgg) return null;
    if (part != null && isEgg != part.startsWith('shell')) return null;
    final nutrient = egg?[1] ?? egg?[2] ?? fruit?[4];
    // An explicit new food cannot inherit an earlier nutrient or mass.
    if (named == null && nutrient != null && pending?.separate == true) {
      return null;
    }
    final next = named == null && nutrient == null
        ? pending
        : PortionQuestion.unweighedRequest(
            '${nutrient ?? "nutrition"} in $food',
            'en',
          );
    if (next == null) return null;
    final tip = isEgg
        ? 'Weigh the raw egg without the shell. A piece count doesn’t tell me its weight.'
        : 'Weigh just the flesh. Leave out the skin and the pit or stone.';
    return WeighingHelp('$tip\n\n${next.prompt}', next);
  }
}
