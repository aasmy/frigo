// Offline comparison of explicit recipe requests. A title is never inferred
// from a list of ingredients or an earlier turn.
typedef RecipeSubject = ({String dish, List<String> tokens});

final _allowed = RegExp(r'^[a-z ,-]+$');
final _token = RegExp('[a-z]+');
final _end = RegExp(r'[.!?]+$');
final _contractions = RegExp(r"\b(?:i'm|we're|i'd|we'd|what's)\b");

List<String> _words(String text) {
  final plain = text
      .toLowerCase()
      .replaceAll('’', "'")
      .replaceAll('&', ' and ')
      .replaceAllMapped(
        _contractions,
        (match) => switch (match[0]) {
          "i'm" => 'i am',
          "we're" => 'we are',
          "i'd" => 'i would',
          "we'd" => 'we would',
          _ => 'what is',
        },
      )
      .trim()
      .replaceFirst(_end, '');
  if (!_allowed.hasMatch(plain)) return const [];
  return _token.allMatches(plain).map((m) => m[0]!).toList();
}

bool _matches(List<String> words, int start, List<String> phrase, int end) {
  if (start + phrase.length > end) return false;
  for (var j = 0; j < phrase.length; j++) {
    if (words[start + j] != phrase[j]) return false;
  }
  return true;
}

class RecipeSubjects {
  final _titles = <String, List<String>>{};
  final _ingredients = <String, List<List<String>>>{};

  RecipeSubjects(
    Iterable<({String id, String title, Iterable<String> ingredients})> menu,
  ) {
    for (final dish in menu) {
      final title = _words(dish.title);
      final ingredients = dish.ingredients.map(_words).toList()
        ..sort((a, b) => b.length.compareTo(a.length));
      if (_titles.containsKey(dish.id) ||
          dish.id.isEmpty ||
          title.isEmpty ||
          ingredients.isEmpty ||
          ingredients.any((e) => e.isEmpty)) {
        throw const FormatException('Invalid recipe');
      }
      _titles[dish.id] = title;
      _ingredients[dish.id] = ingredients;
    }
    if (_titles.isEmpty) throw const FormatException('Missing recipes');
  }

  RecipeSubject? mask(String question) {
    if (question.isEmpty || question.length > 180) return null;
    final words = _words(question);
    String? dish;
    var start = 0;
    var end = 0;
    for (final entry in _titles.entries) {
      for (var i = 0; i <= words.length - entry.value.length; i++) {
        if (!_matches(words, i, entry.value, words.length)) continue;
        if (dish != null) return null;
        dish = entry.key;
        start = i;
        end = i + entry.value.length;
      }
    }
    if (dish == null) return null;
    final products = _ingredients[dish]!;
    final result = <String>[];
    void append(int index, int stop) {
      while (index < stop) {
        final item = products
            .where((p) => _matches(words, index, p, stop))
            .firstOrNull;
        if (item == null) {
          result.add(words[index++]);
        } else {
          result.add('@product');
          index += item.length;
        }
      }
    }

    append(0, start);
    result.add('@dish');
    append(end, words.length);
    return (dish: dish, tokens: List.unmodifiable(result));
  }
}
