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

String requestText(String input) =>
    _openingRemoved(input).replaceFirst(_topicChange, '');

String englishRequest(String input) => requestText(input)
    .toLowerCase()
    .replaceAll('’', "'")
    .replaceFirst(RegExp(r'[?.!]+$'), '')
    .replaceFirst(RegExp(r'^please,? '), '')
    .replaceFirst(RegExp(r',? please$'), '');
