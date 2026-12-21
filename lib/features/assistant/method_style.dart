/// Only change presentation after a complete reviewed method has been chosen.
/// The same steps, including checks for doneness, stay in their original order.
enum MethodStyle {
  normal,
  steps,
  plain;

  static final plainWords = RegExp(
    r'\bin (?:plain|simple|everyday) (?:english|words|language|terms)\b',
    caseSensitive: false,
  );
  static final _separate = RegExp(
    r'\b(?:break ?down|step[ -]by[ -]step|one step at a time|'
    r'beginner|novice|new cook|first[ -]time cook)\b',
    caseSensitive: false,
  );

  static MethodStyle requested(String question) {
    if (plainWords.hasMatch(question)) return plain;
    return _separate.hasMatch(question) ? steps : normal;
  }

  static String removePlainWords(String text) =>
      text.replaceFirst(plainWords, '').trim().replaceAll(RegExp(' +'), ' ');

  static final _terms = {
    RegExp(r'\bal dente\b'): 'firm when you bite into it',
    RegExp(r'\bsauté(?= |$)'): 'cook in a hot pan with a little fat',
    RegExp(r'\bsimmer\b'): 'keep the liquid bubbling gently',
    RegExp(r'\bdiced\b'): 'cut into small cubes',
    RegExp(r'\bsear\b'): 'brown the outside over high heat',
    RegExp(r'\bfold in\b'): 'gently mix in',
    RegExp(r'\bwhisk\b'): 'beat quickly with a whisk or fork',
    RegExp(r'\bwilts\b'): 'softens and shrinks',
  };

  String format(List<String> instructions) {
    if (this == normal) return instructions.join(' ');
    final explained = <RegExp>{};
    String clarify(String step) {
      if (this != plain) return step;
      for (final entry in _terms.entries) {
        if (explained.contains(entry.key)) continue;
        final match = entry.key.firstMatch(step.toLowerCase());
        if (match == null) continue;
        explained.add(entry.key);
        return step.replaceRange(match.end, match.end, ' (${entry.value})');
      }
      return step;
    }

    return instructions.map((step) => '• ${clarify(step)}').join('\n');
  }
}
