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

String englishRequest(String input) => requestText(input)
    .toLowerCase()
    .replaceAll('’', "'")
    .replaceFirst(RegExp(r'[?.!]+$'), '')
    .replaceFirst(RegExp(r'^please,? '), '')
    .replaceFirst(RegExp(r',? please$'), '');
