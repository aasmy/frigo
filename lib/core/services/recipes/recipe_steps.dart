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
