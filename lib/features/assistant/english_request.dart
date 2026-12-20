// Only strip a standalone opening. Keep the complete question, including
// negation, preparation, amounts, ingredient names and safety concerns.
// Safety checks and the conversation history still receive the original.
final _opening = RegExp(
  r'^(?:(?:hi|hey|hello)(?: there)?|(?:good )?(?:morning|afternoon|evening))'
  r'(?:,? frigo)?(?:[!,.]+ | (?=(?:how|what|where|when|can|do|could|are|is|please)\b))'
  r'|^(?:also|frigo), ',
  caseSensitive: false,
);

final _topicChange = RegExp(
  r'^(?:(?:unrelated|different|new|separate|another) question|switching (?:gears|topics)|changing the subject|'
  r'(?:what|how) about (?:a different|another) food)[:,.!] +',
  caseSensitive: false,
);

String _openingRemoved(String input) =>
    input.trim().replaceAll(RegExp(r'\s+'), ' ').replaceFirst(_opening, '');

bool changesTopic(String input) =>
    _topicChange.hasMatch(_openingRemoved(input));

// Only a complete introductory clause about a task, never a food, a
// quantity, a restriction or a preparation, can be set aside. The controller
// keeps the original turn for safety checks, display and provider history.
const _task =
    r'(?:(?:my|the|our|a) )?(?:recipe|meal ideas?|(?:grocery|shopping) list|'
    r'pantry|fridge|kitchen|inventory|receipt|calories|calorie count|shelf life|'
    r'directions for (?:dinner|lunch|breakfast)|what (?:i|we) saved in (?:the |my |our )?(?:fridge|pantry)|'
    r'nutrition (?:facts|numbers|table|label|panel)|'
    r'(?:expiration|expiry|use[- ]by|best[- ]before)(?: date| label)?)';
final _aside = RegExp(
  '^(?:(?:skip|ignore|never mind|forget(?: about)?|set aside) $_task(?: for now)?|'
  r'(?:i|we) can work out (?:which|what) groceries (?:i|we) need|'
  '$_task can wait|'
  "(?:don't|do not) (?:show me|give me|look up) $_task(?: yet)?|"
  "(?:i|we)(?:'ve| have)? (?:(?:already|just) )?(?:checked|seen|read|know) $_task(?: already)?|"
  "(?:i'm|we're|i am|we are) (?:done checking $_task|done shopping|at (?:the )?(?:store|market|supermarket))|"
  r"(?:i|we)(?:'ve| have) (?:already )?(?:finished|done) (?:the |my |our )?(?:grocery )?shopping)"
  r"(?:[.!;,] |,? but )(?:now |first |just )?",
  caseSensitive: false,
);

String? standaloneRequest(String input) {
  if (input.length > 350) return null;
  final text = _openingRemoved(input).replaceAll('’', "'");
  final match = _aside.firstMatch(text);
  if (match == null) return null;
  var rest = text.substring(match.end);
  // Resolve "there" only against a shelf mentioned in this same turn.
  final place = RegExp(
    r'\b(?:checked|checking) (?:the |our |my )?(pantry|fridge)\b',
    caseSensitive: false,
  ).firstMatch(match[0]!);
  if (place != null) {
    rest = rest.replaceFirst(
      RegExp(r'\bin there\b', caseSensitive: false),
      'in the ${place[1]}',
    );
  }
  return rest.isEmpty ? null : rest;
}

String requestText(String input) =>
    _openingRemoved(input).replaceFirst(_topicChange, '');

// Only a complete pause can bridge two turns. Never trim the beginning
// of a correction like “wait, it was a different food”.
const _moment = r'(?:(?:a|one) (?:sec|second|moment|minute))';
final _pause = RegExp(
  '^(?:(?:hang on|hold on|wait)(?: $_moment)?|(?:(?:just|give me) )?$_moment)'
  r"(?:,? (?:while i|to|let me|i need to|i am|i'm) (.+))?$",
);
final _weighing = RegExp(
  r'^(?:(?:get|find|grab) (?:a|the|my) (?:kitchen )?(?:scale|scales)|'
  r'(?:weigh|weighing) (?:it|them|that|this)|check (?:its |the )?weight)$',
);
final _reading = RegExp(
  r'^(?:(?:read|read through) (?:it|that|this|the recipe)|'
  r'(?:check|checking) (?:the|my|our) (?:kitchen|fridge|pantry))$',
);

bool pausesRequest(String input, {required bool weighing}) {
  if (input.length > 95) return false;
  final text = englishRequest(input);
  final match = _pause.firstMatch(text);
  if (match == null) {
    if (!text.startsWith('let me ')) return false;
    final reason = text
        .substring(7)
        .replaceFirst(RegExp(' for $_moment\$'), '');
    return (weighing ? _weighing : _reading).hasMatch(reason);
  }
  final reason = match[1];
  return reason == null || (weighing ? _weighing : _reading).hasMatch(reason);
}

String englishRequest(String input) => requestText(input)
    .toLowerCase()
    .replaceAll('’', "'")
    .replaceFirst(RegExp(r'[?.!]+$'), '')
    .replaceFirst(RegExp(r'^please,? '), '')
    .replaceFirst(RegExp(r',? please$'), '');
