import 'english_request.dart';

// Reorder only complete statements about one food. Capture the full food
// description so preparation and variety still have to match a raw entry.
// Never choose a weight from multiple readings or calculate a net weight.
const _field =
    r'(calories?|energy|protein|fat|carbs?|carbohydrates?|fib(?:er|re)|sodium|potassium)';
const _weight = r'([0-9]{1,4} *(?:g|grams?))';
const _food = r'([a-z]+(?: [a-z]+){0,6}?)';
const _question =
    r"(?:how (?:many|much) (?:(?:grams?|g) of )?|what(?:'s| is) (?:the )?)"
    '$_field'
    r'(?: content| count)?(?: (?:do i get|would i get|would that be|is that|does it contain))?$';

final _weightFirst = RegExp(
  '^at $_weight (?:of )?(?:edible )?$_food[,.] $_question',
);
final _reportedWeight = RegExp(
  '^i (?:just )?(?:re)?weighed (?:(?:the|my|an?) )?$_food'
  '(?:[,:]| and got) $_weight[,.] $_question',
);
final _foodFirst = RegExp(
  r'^(?:i (?:just )?weighed (?:(?:the|my) )?|(?:the|my) )'
  r'(?:edible )?(?:(?:portion|serving) of (?:my |the )?)?'
  '$_food(?: alone)? (?:weighs|weighed|was|is|at) $_weight[,.] $_question',
);
final _portion = RegExp(
  '^how (?:many|much) (?:(?:grams?|g) of )?$_field '
  '(?:would|does|will) (?:a|the|that|this) (?:portion|serving|helping) of $_food (?:have|contain|provide)'
  r'$',
);
final _listed = RegExp(
  r'^(?:i|we) (?:found|saw) (?:the |my |our )?'
  '$_food on (?:my|our|the) (?:shopping|grocery) list[.,] '
  r"what(?:'s| is) (?:its|the) "
  '$_field'
  r'(?: content)?(?: by weight)?$',
);
final _beforeCooking = RegExp(
  '^(?:i|we) (?:may|might|will) cook (?:my |the |our )?$_food later[, ]+but '
  '(?:how (?:many|much)|what (?:is|are) the) $_field '
  r"(?:(?:is|are) (?:there )?)?(?:in it )?while it(?:'s| is) raw$",
);

// Keep the complete object of the request. No matching a shorter food
// inside a sauce, recipe name, alternative, estimate or second ingredient.
const _intent =
    r'(?:(?:can|could|would) you |(?:can|could|may) (?:i|we) (?:see|get|check) )?'
    r"(?:(?:look up|find|show me|tell me|check|calculate|work out|give me|what about|what is|what are|what's|what|"
    r"(?:i (?:need|want)|i(?:'d| would) (?:like|love))(?: to (?:know|check|calculate|find out))?) )?"
    r'(?:(?:how many|how much) )?(?:the |a )?';
final _direct = RegExp(
  '^$_intent$_field(?: content| count| figure)? '
  '(?:(?:is|are) (?:there )?)?(?:from|in|of|for|on|i ate with|(?:would|can|could|will) (?:i|we) get from) '
  '(?:(?:my|the|this|these|our) )?(?:$_weight (?:(?:portion |serving )?of )?)?$_food'
  r'(?: by weight| for me| alone| today| before i cook (?:it|them))?$',
);
final _byPortion = RegExp(
  '^how (?:much|many) $_field (?:does|would) (?:an? |the |my )?$_food have if (?:my|the) (?:serving|portion) weighs $_weight'
  r'$',
);
final _overview = RegExp(
  '^$_intent(?:nutrient|nutrition)(?: breakdown| facts) (?:on|for|of|in) $_food'
  r'(?: alone)?$',
);
final _eaten = RegExp(
  r"^(?:i(?:'ve| have)? (?:set aside|weighed|had|eaten|ate)) "
  '$_weight (?:of )?$_food(?: for myself)?[.,] '
  r'(?:(?:can|could) (?:we|you) check|how (?:many|much)|what is) (?:the )?'
  '$_field'
  r'(?: is that)?$',
);
final _forWeight = RegExp(
  '^for $_weight (?:of )?$_food,? '
  r"(?:i'd like|i want|i need|can you show me) (?:the )?"
  '$_field'
  r'$',
);
final _aboutFood = RegExp(
  r"^(?!i (?:just )?(?:ate|had|weighed) )(?:i'm thinking of eating (?:a |an )?|i haven't weighed (?:my |the )?|"
  r'i have a (?:small |large )?(?:serving|portion) of |do you know what my bowl of )?'
  '$_food(?: yet)?[,.]? '
  r'(?:how (?:much|many)|how do i get its|would give me in|and want to check the) '
  '$_field'
  r'$',
);

String _name(String field) => switch (field) {
  'calorie' => 'calories',
  'carb' || 'carbohydrate' => 'carbs',
  _ => field,
};

final _tracking = RegExp(
  r"^i(?:'m| am) tracking "
  '$_field[.,] how (?:much|many) (?:is|are) in $_food'
  r'$',
);
final _counted = RegExp(
  '^how (?:much|many) $_field do (?:these|those|my) $_food (?:have|contain)'
  r'$',
);
final _weighing = RegExp(
  '^how (?:much|many) $_field (?:is|are) in (?:fresh )?raw $_food weighing $_weight'
  r'$',
);
final _same = RegExp(
  r'^(?:(?:and )?(?:what|how) about |(?:can|could) you give me )(?:the )?(?:dietary )?'
  '$_field(?: for (?:that|the same) (?:amount|weight|portion))?(?: too)?'
  r'$',
);
final _samePortion = RegExp(
  '^how (?:much|many) $_field (?:would|does) (?:that same|that|the same) (?:amount|weight|portion) (?:have|contain|provide)'
  r'$',
);

String? englishPortionRequest(String original) {
  if (original.length > 220) return null;
  final text = englishRequest(original);
  final tracking = _tracking.firstMatch(text) ?? _counted.firstMatch(text);
  if (tracking != null) return '${_name(tracking[1]!)} in ${tracking[2]}';
  final weighing = _weighing.firstMatch(text);
  if (weighing != null) {
    return '${_name(weighing[1]!)} in ${weighing[3]} of raw ${weighing[2]}';
  }
  final same = _same.firstMatch(text) ?? _samePortion.firstMatch(text);
  if (same != null) return _name(same[1]!);
  final at =
      _weightFirst.firstMatch(text) ??
      _eaten.firstMatch(text) ??
      _forWeight.firstMatch(text);
  if (at != null) return '${_name(at[3]!)} in ${at[1]} of ${at[2]}';
  final weighed =
      _foodFirst.firstMatch(text) ?? _reportedWeight.firstMatch(text);
  if (weighed != null) {
    return '${_name(weighed[3]!)} in ${weighed[2]} of ${weighed[1]}';
  }
  final portion = _portion.firstMatch(text);
  if (portion != null) return '${_name(portion[1]!)} in ${portion[2]}';
  final linked =
      _listed.firstMatch(text) ??
      _beforeCooking.firstMatch(text) ??
      _aboutFood.firstMatch(text);
  if (linked != null) return '${_name(linked[2]!)} in ${linked[1]}';
  final per = _byPortion.firstMatch(text);
  if (per != null) return '${_name(per[1]!)} in ${per[3]} of ${per[2]}';
  final facts = _overview.firstMatch(text);
  if (facts != null) return 'nutrition in ${facts[1]}';
  final direct = _direct.firstMatch(text);
  if (direct != null) {
    final amount = direct[2] == null ? '' : '${direct[2]} of ';
    return '${_name(direct[1]!)} in $amount${direct[3]}';
  }
  return null;
}
