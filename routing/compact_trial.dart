// Offline parity and latency check. No model or conversation assets in the app.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

const _labels = [
  'meal',
  'nutrition',
  'stock',
  'shopping',
  'dates',
  'storage',
  'allergen',
  'health',
  'other',
];
const _limit = 1024 * 1024;
final _token = RegExp('[a-z]+|[0-9]+');

Set<String> _terms(String text, String kind) {
  if (text.isEmpty || text.length > 500) {
    throw const FormatException('Invalid question length');
  }
  final words = _token.allMatches(text.toLowerCase()).map((m) {
    final word = m[0]!;
    return word.codeUnitAt(0) <= 57 ? '#' : word;
  }).toList();
  if (words.isEmpty) throw const FormatException('No English tokens');
  if (kind == 'words') {
    return {
      ...words,
      for (var i = 1; i < words.length; i++) '${words[i - 1]} ${words[i]}',
    };
  }
  return {
    for (final token in words)
      for (final word in ['^$token\$'])
        for (var width = 3; width <= 5; width++)
          for (var i = 0; i + width <= word.length; i++)
            word.substring(i, i + width),
  };
}

class _Classifier {
  final String kind;
  final Map<String, int> lookup;
  final Int8List values;
  final List<double> bias;
  final List<double> scales;
  _Classifier(this.kind, this.lookup, this.values, this.bias, this.scales);

  static _Classifier load(File source, String kind) {
    if (source.lengthSync() > _limit) {
      throw const FormatException('File too large');
    }
    final data = jsonDecode(source.readAsStringSync()) as Map<String, dynamic>;
    final labels = (data['labels'] as List).cast<String>();
    if (data['version'] != 1 ||
        data['kind'] != kind ||
        labels.length != _labels.length ||
        labels.indexed.any((e) => _labels[e.$1] != e.$2)) {
      throw const FormatException('Unknown format');
    }
    List<double> read(String key) {
      final vector = (data[key] as List)
          .cast<num>()
          .map((n) => n.toDouble())
          .toList();
      if (vector.length != labels.length ||
          vector.any(
            (v) => !v.isFinite || v.abs() > 100 || (key == 'scales' && v <= 0),
          )) {
        throw const FormatException('Invalid parameters');
      }
      return vector;
    }

    final vocabulary = (data['vocabulary'] as List).cast<String>();
    final lookup = <String, int>{};
    for (final (i, word) in vocabulary.indexed) {
      if (word.isEmpty || (i > 0 && vocabulary[i - 1].compareTo(word) >= 0)) {
        throw const FormatException('Invalid term order');
      }
      lookup[word] = i;
    }
    final bytes = Int8List.sublistView(base64Decode(data['data'] as String));
    if (lookup.isEmpty ||
        bytes.length != labels.length * lookup.length ||
        bytes.contains(-128)) {
      throw const FormatException('Invalid coefficients');
    }
    return _Classifier(kind, lookup, bytes, read('bias'), read('scales'));
  }

  List<double> scores(String text) {
    final n = _labels.length;
    final sums = List.filled(n, 0);
    var count = 0;
    for (final term in _terms(text, kind)) {
      final index = lookup[term];
      if (index == null) continue;
      count++;
      for (var i = 0; i < n; i++) {
        sums[i] += values[index * n + i];
      }
    }
    if (count == 0) return List.filled(n, 1 / n);
    final logits = List.generate(
      n,
      (i) => sums[i] * scales[i] / sqrt(count) + bias[i],
    );
    final peak = logits.reduce(max);
    final p = logits.map((x) => exp(x - peak)).toList();
    final total = p.reduce((a, b) => a + b);
    return p.map((x) => x / total).toList();
  }
}

String _winner(List<double> row) => _labels[row.indexOf(row.reduce(max))];

void main(List<String> args) {
  if (args.length != 2) {
    throw ArgumentError(
      'Specify directory of local parameters and parity cases',
    );
  }
  final watch = Stopwatch()..start();
  final heads = [
    for (final kind in ['words', 'spans'])
      _Classifier.load(File('${args[0]}/$kind.json'), kind),
  ];
  final loadMicros = watch.elapsedMicroseconds;
  final cases = jsonDecode(File(args[1]).readAsStringSync()) as List;
  if (cases.isEmpty) throw const FormatException('No inputs');
  final timings = <int>[];
  var peak = 0.0;
  for (final entry in cases.cast<Map<String, dynamic>>()) {
    final text = entry['question'] as String;
    watch.reset();
    final scores = [for (final head in heads) head.scores(text)];
    timings.add(watch.elapsedMicroseconds);
    for (final (i, head) in heads.indexed) {
      final expected = (entry[head.kind] as List)
          .cast<num>()
          .map((v) => v.toDouble())
          .toList();
      if (expected.length != _labels.length ||
          _winner(scores[i]) != _winner(expected)) {
        throw StateError('Classifier choices differ');
      }
      for (var j = 0; j < expected.length; j++) {
        final delta = (scores[i][j] - expected[j]).abs();
        if (!delta.isFinite || delta > 1e-9) {
          throw StateError('Probabilities differ');
        }
        peak = max(peak, delta);
      }
    }
  }
  timings.sort();
  stdout.writeln(
    jsonEncode({
      'cases': cases.length,
      'maxError': peak,
      'loadUs': loadMicros,
      'medianUs': timings[timings.length ~/ 2],
      'p95Us': timings[(timings.length * 0.95).ceil() - 1],
    }),
  );
}
