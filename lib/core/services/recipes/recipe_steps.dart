import 'dart:convert';

// Only match a label at the beginning. Leave decimals, times and ratios intact.
final _number = RegExp(
  r'^(?:(?:step|paso|الخطوة)\s*[0-9٠-٩]{1,3}(?:[.):\-]|\s|$)|[0-9٠-٩]{1,3}[.):](?![0-9٠-٩]))\s*',
  caseSensitive: false,
);

/// The checklist already supplies the step numbers, including for saved meals.
List<String> recipeSteps(Iterable<String> lines) => lines
    .map((line) => line.trim().replaceFirst(_number, ''))
    .where((step) => step.isNotEmpty)
    .toList();

/// Respect source line breaks. Some recipes instead use one long paragraph.
List<String> parseRecipeInstructions(String text) {
  final lines = const LineSplitter()
      .convert(text)
      .where((s) => s.trim().isNotEmpty)
      .toList();
  if (lines.length != 1) return recipeSteps(lines);
  final paragraph = lines.single;
  final breaks = RegExp(r'[.!?؟]\s+(?=[A-Z0-9ÁÉÍÓÚÑ٠-٩ء-ي])');
  var start = 0;
  final sentences = <String>[];
  for (final match in breaks.allMatches(paragraph)) {
    sentences.add(paragraph.substring(start, match.end));
    start = match.end;
  }
  sentences.add(paragraph.substring(start));
  return recipeSteps(sentences);
}

final _duration = RegExp(
  r'(?<![\d./])(?:(?:(\d+)[ -]+)?(\d+)\s*/\s*(\d+)|(\d+(?:[.,]\d+)?|\.\d+))'
  r'\s*(hours?|hrs?|minutes?|mins?)\b',
  caseSensitive: false,
);

/// Estimate from the first few timed steps. Read the entire quantity so
/// "1/2 hour" and "1.5 hours" never become two hours or five hours.
int? instructionMinutes(String instructions) {
  final text = instructions
      .replaceAll('½', ' 1/2')
      .replaceAll('¼', ' 1/4')
      .replaceAll('¾', ' 3/4')
      .replaceAll('⁄', '/');
  var minutes = 0.0;
  for (final match in _duration.allMatches(text).take(4)) {
    final double amount;
    if (match[4] != null) {
      amount = double.parse(match[4]!.replaceAll(',', '.'));
    } else {
      final denominator = double.parse(match[3]!);
      if (denominator == 0) continue;
      final whole = double.parse(match[1] ?? '0');
      amount = whole + double.parse(match[2]!) / denominator;
    }
    if (!amount.isFinite) continue;
    minutes += amount * (match[5]!.toLowerCase().startsWith('h') ? 60 : 1);
  }
  return minutes > 0 && minutes.isFinite ? minutes.ceil() : null;
}
