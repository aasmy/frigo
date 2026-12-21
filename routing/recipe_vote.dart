import 'dart:convert';
import 'dart:math' as math;

import 'recipe_request.dart';
import 'recipe_subject.dart';

typedef MethodDecision = ({
  RecipeSubject subject,
  double score,
  bool supported,
  bool requested,
  bool accepted,
});

final _cue =
    'make cook prepare recipe method process steps technique instructions '
            'directions cooking making preparing assemble assembly'
        .split(' ')
        .toSet();
final _deny =
    'no not never without avoid skip instead stop enough under over '
            'vegan vegetarian halal pescatarian only except'
        .split(' ')
        .toSet();

class RecipeVote {
  static const maxLength = 256 * 1024;
  final Set<String> _words;
  final Map<String, int> _weights;
  final double _scale;
  final double _threshold;

  RecipeVote._(this._words, this._weights, this._scale, this._threshold);

  // The offline export is canonical, with no padding or duplicate keys.
  factory RecipeVote.decode(String text) {
    if (text.isEmpty || text.length > maxLength) {
      throw const FormatException('Invalid table length');
    }
    final data = jsonDecode(text);
    if (data is! Map<String, dynamic> ||
        data.length != 5 ||
        data['version'] is! int ||
        data['version'] != 1) {
      throw const FormatException('Unknown table format');
    }
    final words = data['words'];
    final weights = data['weights'];
    final scale = data['scale'];
    final threshold = data['threshold'];
    if (words is! List ||
        words.isEmpty ||
        words.length > 4096 ||
        weights is! Map<String, dynamic> ||
        weights.isEmpty ||
        weights.length > 16384 ||
        scale is! num ||
        !scale.isFinite ||
        scale <= 0 ||
        scale > 1 ||
        threshold is! num ||
        !threshold.isFinite ||
        threshold < 0.80 ||
        threshold > 1) {
      throw const FormatException('Invalid table parameters');
    }
    final word = RegExp(r'^[a-z]{1,48}$');
    final vocabulary = <String>{};
    for (final item in words) {
      if (item is! String || !word.hasMatch(item) || !vocabulary.add(item)) {
        throw const FormatException('Invalid vocabulary');
      }
    }
    final feature = RegExp(
      r'^(?:[a-z]+|@product|@dish|[\^$<>])(?: (?:[a-z]+|@product|@dish|[\^$<>])){0,2}$',
    );
    final table = <String, int>{};
    for (final entry in weights.entries) {
      final value = entry.value;
      if (entry.key.length > 146 ||
          !feature.hasMatch(entry.key) ||
          value is! int ||
          value.abs() > 127) {
        throw const FormatException('Invalid term weight');
      }
      table[entry.key] = value;
    }
    if (jsonEncode(data) != text) {
      throw const FormatException('Noncanonical table');
    }
    return RecipeVote._(
      vocabulary,
      table,
      scale.toDouble(),
      threshold.toDouble(),
    );
  }

  double _score(List<String> tokens) {
    final seq = ['^', ...tokens, r'$'];
    final terms = <String>{};
    for (var i = 0; i < seq.length; i++) {
      terms.add(seq[i]);
      if (i > 0) terms.add('${seq[i - 1]} ${seq[i]}');
      if (i > 1) terms.add('${seq[i - 2]} ${seq[i - 1]} ${seq[i]}');
    }
    var side = '<';
    for (final word in tokens) {
      if (word == '@dish') {
        side = '>';
      } else {
        terms.add('$side $word');
      }
    }
    var total = 0;
    for (final term in terms) {
      total += _weights[term] ?? 0;
    }
    return 1 / (1 + math.exp((-_scale * total).clamp(-700, 700)));
  }

  MethodDecision? evaluate(RecipeSubjects menu, String text) {
    final subject = menu.mask(text);
    if (subject == null) return null;
    final tokens = subject.tokens;
    final score = _score(tokens);
    final supported =
        hasProductLinks(tokens) &&
        tokens.any(_cue.contains) &&
        !tokens.any(_deny.contains) &&
        tokens.every(
          (t) => t == '@dish' || t == '@product' || _words.contains(t),
        );
    final requested = asksForMethod(tokens);
    return (
      subject: subject,
      score: score,
      supported: supported,
      requested: requested,
      accepted: supported && requested && score > _threshold,
    );
  }
}
