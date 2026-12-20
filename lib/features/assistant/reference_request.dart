import '../../core/services/nutrition.dart';
import 'english_request.dart';

/// A second pass for longer English questions. The only output is a
/// complete request for the ordinary single-food parser. Every remaining
/// word must belong to the request, or the whole candidate is rejected.
class ReferenceRequest {
  const ReferenceRequest._(this._text, this._nutrient, this._weight);

  final String _text;
  final String _nutrient;
  final String? _weight;

  static final _field = RegExp(
    r'\b(?:calories?|energy|protein|carbs?|carbohydrates?|fat|sodium|potassium|fib(?:er|re)|nutrition(?:al)?|macros)\b',
  );
  static final _grams = RegExp(r'\b[1-9][0-9]{0,3} *(?:grams?|g)\b');
  static final _allowed = RegExp(r"^[a-z0-9 ,.'?!]+$");

  static ReferenceRequest? candidate(String input) {
    if (input.length > 220) return null;
    var text = englishRequest(input);
    if (!_allowed.hasMatch(text)) return null;
    final fields = _field.allMatches(text).take(2).toList();
    if (fields.length != 1) return null;
    final field = fields.single[0]!;
    text = text.replaceFirst(_field, '%');
    final weight = _grams.firstMatch(text)?[0];
    if (weight != null) text = text.replaceFirst(_grams, '#');
    // Another reading, a range, a fraction, or an unsupported unit.
    if (RegExp(r'[0-9]').hasMatch(text)) return null;
    return ReferenceRequest._(text, field, weight);
  }

  // A measured portion is one indivisible phrase. Never take a number
  // from a separate clause or from the requested nutrient.
  static final _measured = RegExp(
    r'(?:(?:a|my|the) )?# (?:(?:serving|portion|helping) )?(?:of )?(?:edible )?(?:raw |fresh )?@'
    r'|(?:(?:the|my) )?(?:(?:edible )?(?:portion|serving) of )?(?:raw |fresh )?@ '
    r'(?:weighs|weighed|weighing|is|was) #',
  );
  static final _unmeasured = RegExp(
    r"(?:(?:a|an|the|my|some|these|this|that) )?(?:(?:small |large |medium )?"
    r'(?:handful|bowl|portion|serving|couple|slice|piece|helping) of )?(?:raw |fresh )?@',
  );
  static final _intro = RegExp(
    r"^(?:for my notes,? )?(?:i'm curious about |how do i find out |"
    r"would it be possible to |are you able to |would you mind |"
    r"i(?:'d| would) (?:like|love) (?:to (?:see |know )?)?)?",
  );
  static final _ask = RegExp(
    r"^(?:(?:can|could|would|may) (?:i|you|we) |do you |i (?:want|need) )?"
    r"(?:(?:help (?:me )?)?(?:check|checking|read|look up|show me|give me|tell me|see|calculating|calculate|"
    r"work out|track|have|get|find) )?"
    r"(?:(?:how (?:many|much)|what(?:'s| is| are| would| about| amount of)) )?(?:a |the |its )?%$",
  );
  static final _fieldDescription = RegExp(
    r'% (?:facts|information|info|breakdown|numbers|total|count|content|value|figure)\b',
  );
  static final _foodLast = RegExp(
    r'^(.+?%) (?:in|for|from|on|of|is in|are in|are we talking for|comes? from|'
    r'(?:do|would|will|can) i get (?:from|if i eat)) @'
    r'(?: before i cook (?:it|them)| for (?:lunch|dinner|breakfast)| for me| alone| today| this (?:morning|evening))?$',
  );
  static final _weighedFirst = RegExp(
    r"^(?:(?:i(?:'ve| have)? (?:(?:only|just) )?(?:used|counted|ate|had|(?:measured|weighed)(?: out)?|put)|if i use|"
    r'the portion is|my snack is|for) )?@(?: on (?:the scale|my plate)| for (?:lunch|dinner|breakfast)(?: today)?|, raw)?'
    r'[,.]? (?:and want to know )?(.+?%|%)'
    r'(?: did that add| does that work out to| does it (?:have|give me)| for me| be)?$',
  );
  static final _contribution = RegExp(
    r"^(?:(?:if i (?:use|eat|add)|i (?:counted|weighed|had|used)) )?@"
    r"(?: on (?:my plate|the scale))?[,.]? "
    r"(?:what would (?:that|it) (?:add|give me) in|what(?:'s| is) (?:that|it) in) %$",
  );
  static final _reverse = RegExp(
    r'^(?:(?:can|could|would) (?:i|we|you) (?:check|look up) @ for %|'
    r"what does @ (?:contribute|provide) in %|"
    r"(?:(?:can|could|would) you (?:check|look up|find|tell me|show me) )?how (?:much|many) % @ (?:has|have|contains?))$",
  );
  static final _missing = RegExp(
    r"^(?:i (?:forgot to|haven't been able to) weigh|i've got|i have) @"
    r"(?:[.,] | and )(.+?%)(?: once i do| if i weigh (?:it|them))?$",
  );
  static final _unweighedEnd = RegExp(
    r"(?:\. (?:which|what) weight (?:would|do) you need| if i weigh (?:it|them)|"
    r" i (?:have|squeezed|just picked))$",
  );

  String? resolve(Nutrition data) {
    final span = data.singleRawMention(_text);
    if (span == null) return null;
    final food = span[0]!;
    var frame = _text.replaceRange(span.start, span.end, '@');
    final phrase = _weight == null ? _unmeasured : _measured;
    if (!phrase.hasMatch(frame)) return null;
    frame = frame
        .replaceFirst(phrase, '@')
        .replaceFirst(_intro, '')
        .replaceFirst(_fieldDescription, '%');
    if (_weight == null) frame = frame.replaceFirst(_unweighedEnd, '');
    final request =
        _foodLast.firstMatch(frame)?[1] ??
        _weighedFirst.firstMatch(frame)?[1] ??
        (_weight == null ? _missing.firstMatch(frame)?.group(1) : null);
    if (!_reverse.hasMatch(frame) &&
        !_contribution.hasMatch(frame) &&
        (request == null || !_ask.hasMatch(request))) {
      return null;
    }
    final field = switch (_nutrient) {
      'calorie' => 'calories',
      'carb' || 'carbohydrate' => 'carbs',
      'nutritional' => 'nutrition',
      _ => _nutrient,
    };
    return _weight == null ? '$field in $food' : '$field in $_weight of $food';
  }
}
