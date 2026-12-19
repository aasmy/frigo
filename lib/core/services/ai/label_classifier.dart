import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/enums.dart';
import '../../utils/search_key.dart';

final categoryClassifierProvider = FutureProvider(
  (ref) => LabelClassifier.load('categories'),
);

/// A sparse linear classifier with quantized weights. Unknown inputs abstain.
class LabelClassifier {
  LabelClassifier._(Map<String, dynamic> data)
    : _labels = (data['labels'] as List).cast<String>(),
      _weights = data['weights'] as Map<String, dynamic>,
      _bias = (data['bias'] as List).cast<int>(),
      _threshold = (data['threshold'] as num).toDouble();

  static Future<LabelClassifier> load(String asset) async {
    final source = await rootBundle.loadString('assets/data/$asset.json');
    return LabelClassifier._(jsonDecode(source) as Map<String, dynamic>);
  }

  final List<String> _labels;
  final Map<String, dynamic> _weights;
  final List<int> _bias;
  final double _threshold;
  static final _words = RegExp('[a-zء-ي]+');

  FoodCategory? category(String name) {
    final label = classify(name);
    return FoodCategory.values.where((c) => c.name == label).firstOrNull;
  }

  String? classify(String input) {
    if (input.length > 256) return null;
    final terms = <String>{};
    for (final match in _words.allMatches(kitchenSearchKey(input))) {
      final word = match.group(0)!;
      terms.add('=$word');
      final padded = '^$word\$';
      for (final n in [3, 4]) {
        for (var i = 0; i + n <= padded.length; i++) {
          terms.add(padded.substring(i, i + n));
        }
      }
    }
    terms.removeWhere((t) => !_weights.containsKey(t));
    if (!terms.any((t) => t.startsWith('='))) return null;
    final sums = List.filled(_labels.length, 0);
    for (final term in terms) {
      final weights = _weights[term] as List;
      for (var i = 0; i < sums.length; i++) {
        sums[i] += weights[i] as int;
      }
    }
    final norm = sqrt(terms.length);
    final scores = [
      for (var i = 0; i < sums.length; i++) (_bias[i] + sums[i] / norm) / 100,
    ];
    final top = scores.reduce(max);
    final score = 1 / scores.fold<double>(0, (sum, x) => sum + exp(x - top));
    return score >= _threshold ? _labels[scores.indexOf(top)] : null;
  }
}
