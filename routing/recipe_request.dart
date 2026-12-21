// A score alone cannot distinguish an offer from a cooking request.
final _request = RegExp(
  r"^(?:(?:please|kindly) )?(?:"
  r"(?:can|could|would|will|may|might) (?:you|i|we|somebody|someone) |"
  r"do you have (?:a|an|any) (?:recipe|method|guide|instructions|steps) |"
  r"how (?:would|can|do|does|might|could|should|to) |"
  r"what (?:steps|is|are|do|should|method|technique) |"
  r"where (?:should|can|do|would) (?:i|we) (?:start|begin) |"
  r"(?:give|teach|show|help|tell|guide|walk|take|talk) (?:me|us|a beginner|a novice|a new cook) |"
  r"(?:explain|outline|describe|demonstrate|break down|make|prepare|cook) |"
  r"(?:i|we|my family|our family) (?:would (?:like|love)|need|want|could use) |"
  r"(?:i am|we are) (?:(?:a|an) (?:beginner|new cook|novice) (?:and )?)?"
  r"(?:looking for|trying to|hoping to|would like|curious about|learning to) )",
);
final _other = RegExp(
  r"\b(?:when|time|if|before|after|instead|have enough|on hand|have in|"
  r"(?:would|might|could) you (?:like|want|love|use)|do you want|"
  r"(?:(?:can|may|could|should|might) (?:i|we)|"
  r"(?:i|we) (?:would (?:like|love)|want|need) to|"
  r"(?:i am|we are) (?:trying|hoping) to) "
  r"(?:teach|show|give|tell|help|guide|explain|share|describe|demonstrate|walk|talk)|"
  r"do (?:i|we) have|what (?:do|will|would) (?:i|we) need (?:at|in|for|to)|"
  r"(?:teach|show|tell|give|send|guide|walk|help) (?:you|my|our|someone|somebody)|"
  r"prepare for|recipe with my|recipe with our|made by|for someone|for somebody)\b",
);

final _begin = RegExp(
  r'\b(?:first time cook|one step at a time|for the first time)\b',
);
final _like = RegExp(r'\bwould (?:love|like) it if you (?:could|would)\b');
final _start = RegExp(r'\b(?:start|begin) if (?:i|we) want to\b');
final _steps = RegExp(r'\bsteps you take when you\b');

bool hasProductLinks(List<String> tokens) {
  const links = {'with', 'using', 'featuring', 'including', 'and'};
  for (var i = 0; i < tokens.length; i++) {
    if (tokens[i] == '@product' && (i == 0 || !links.contains(tokens[i - 1]))) {
      return false;
    }
  }
  return tokens.where((t) => t == '@dish').length == 1;
}

bool asksForMethod(List<String> tokens) {
  if (!hasProductLinks(tokens)) return false;
  final body = tokens
      .join(' ')
      .replaceAll(_begin, 'beginner')
      .replaceAll(_like, 'would like')
      .replaceAll(_start, 'start to')
      .replaceAll(_steps, 'steps to');
  return _request.hasMatch(body) && !_other.hasMatch(body);
}
