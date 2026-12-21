// Replays private reference decisions without any app data or network access.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'recipe_subject.dart';
import 'recipe_vote.dart';

void main(List<String> args) {
  if (args.length != 3) {
    throw const FormatException('Expected table, fixture and variant');
  }
  final source = File(args[0]);
  if (!source.existsSync() || source.lengthSync() > RecipeVote.maxLength) {
    throw const FormatException('Missing or oversized score table');
  }
  final load = Stopwatch()..start();
  final vote = RecipeVote.decode(source.readAsStringSync());
  load.stop();
  final data =
      jsonDecode(File(args[1]).readAsStringSync()) as Map<String, dynamic>;
  final menu = RecipeSubjects(
    (data['menu'] as List).map(
      (d) => (
        id: d['id'] as String,
        title: d['title'] as String,
        ingredients: (d['ingredients'] as List).cast<String>(),
      ),
    ),
  );
  final cases = (data['cases'] as List).cast<Map<String, dynamic>>();
  if (cases.isEmpty) throw const FormatException('No parity cases');
  var worst = 0.0;
  var rejected = 0;
  var accepted = 0;
  for (final (index, row) in cases.indexed) {
    final result = vote.evaluate(menu, row['q']);
    if (result == null && row['dish'] == null) {
      rejected++;
      continue;
    }
    if (result == null ||
        result.subject.dish != row['dish'] ||
        result.subject.tokens.join(' ') != (row['tokens'] as List).join(' ') ||
        result.requested != row['requested']) {
      throw StateError('Subject mismatch on record $index');
    }
    final expected = row[args[2]] as Map<String, dynamic>;
    final delta = (result.score - (expected['score'] as num)).abs();
    if (!delta.isFinite ||
        delta > 1e-12 ||
        result.supported != expected['supported'] ||
        result.accepted != expected['accepted']) {
      throw StateError('Score or decision mismatch on record $index');
    }
    worst = math.max(worst, delta);
    if (result.accepted) accepted++;
  }

  final times = <int>[];
  final timer = Stopwatch();
  for (var pass = 0; pass < 5; pass++) {
    var count = 0;
    for (final row in cases) {
      timer.reset();
      timer.start();
      final yes = vote.evaluate(menu, row['q'])?.accepted ?? false;
      timer.stop();
      if (yes) count++;
      times.add(timer.elapsedTicks);
    }
    if (count != accepted) throw StateError('Inconsistent repeated decision');
  }
  times.sort();
  double micros(double p) =>
      times[((times.length - 1) * p).round()] * 1e6 / timer.frequency;
  stdout.writeln(
    jsonEncode({
      'variant': args[2],
      'count': cases.length,
      'unmasked': rejected,
      'accepted': accepted,
      'largestError': worst,
      'loadUs': load.elapsedMicroseconds,
      'runs': times.length,
      'medianUs': micros(0.5),
      'p95Us': micros(0.95),
      'p99Us': micros(0.99),
    }),
  );
}
