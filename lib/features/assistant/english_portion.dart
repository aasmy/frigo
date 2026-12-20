import 'english_request.dart';

// Reorder only complete statements about one food. Capture the full food
// description so preparation and variety still have to match a raw entry.
// Never choose a weight from multiple readings or calculate a net weight.
const _field =
    r'(calories?|energy|protein|fat|carbs?|carbohydrates?|fib(?:er|re)|sodium)';
const _weight = r'([0-9]{1,4} *(?:g|grams?))';
const _food = r'([a-z]+(?: [a-z]+){0,6}?)';
const _question =
    r"(?:how (?:many|much) (?:(?:grams?|g) of )?|what(?:'s| is) (?:the )?)"
    '$_field'
    r'(?: content| count)?(?: (?:do i get|would i get|would that be|is that|does it contain))?$';

final _weightFirst = RegExp(
  '^at $_weight (?:of )?(?:edible )?$_food[,.] $_question',
);
final _foodFirst = RegExp(
  r'^(?:i (?:just )?weighed (?:(?:the|my) )?|(?:the|my) )'
  r'(?:edible (?:portion of (?:my |the )?)?)?'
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
  'how (?:many|much) $_field '
  r"(?:is|are) (?:there )?(?:in it )?while it(?:'s| is) raw$",
);

String _name(String field) => switch (field) {
  'calorie' => 'calories',
  'carb' || 'carbohydrate' => 'carbs',
  _ => field,
};

String? englishPortionRequest(String original) {
  if (original.length > 220) return null;
  final text = englishRequest(original);
  final at = _weightFirst.firstMatch(text);
  if (at != null) return '${_name(at[3]!)} in ${at[1]} of ${at[2]}';
  final weighed = _foodFirst.firstMatch(text);
  if (weighed != null) {
    return '${_name(weighed[3]!)} in ${weighed[2]} of ${weighed[1]}';
  }
  final portion = _portion.firstMatch(text);
  if (portion != null) return '${_name(portion[1]!)} in ${portion[2]}';
  final linked = _listed.firstMatch(text) ?? _beforeCooking.firstMatch(text);
  if (linked != null) return '${_name(linked[2]!)} in ${linked[1]}';
  return null;
}
