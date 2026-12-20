import 'dart:convert';
import 'dart:ui' show Locale;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/services/nutrition.dart';
import 'package:pantry_ai/features/assistant/portion_answer.dart';
import 'package:pantry_ai/features/assistant/portion_table.dart'
    show PortionTable;
import 'package:pantry_ai/l10n/generated/app_localizations.dart';

Future<Map<String, dynamic>> _records(String table) async =>
    jsonDecode(await rootBundle.loadString('assets/data/$table.json'))
        as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'direct choices cover each raw record once and require edible grams',
    () async {
      final data = await Nutrition.load();
      final strings = lookupAppLocalizations(const Locale('en'));
      final rows = await _records('nutrition');
      final ids = {
        for (final row in rows.values)
          if (row[1] == true) row[0] as int,
      };
      final choices = data.rawFoods('').toList();
      expect(choices.length, ids.length);
      expect(
        choices.map((name) => data.lookup(name)?.id),
        unorderedEquals(ids),
      );
      expect(
        data.rawFoods('ApPlE'),
        containsAll(['apple', 'apple without skin']),
      );
      expect(
        data.rawFoods('broccoli'),
        containsAll(['broccoli florets', 'broccoli stalks']),
      );
      expect(data.rawFoods('apples'), contains('apples'));
      expect(data.rawFoods('cooked apples'), isEmpty);
      for (final grams in [null, -5, 0, 5001]) {
        expect(PortionTable.measure(data, 'apple', grams, strings), isNull);
      }
      expect(PortionTable.measure(data, 'apple pie', 100, strings), isNull);
      for (final name in choices) {
        final table = PortionTable.measure(data, name, 83, strings)!;
        expect(table.id, rows[name][0]);
        final facts = data.lookup(name)!;
        expect(table.rows.containsKey(Nutrient.fiber), facts.fiber != null);
        expect(table.rows.containsKey(Nutrient.sodium), facts.sodiumMg != null);
        expect(facts.potassiumMg, isNotNull);
        expect(table.rows.containsKey(Nutrient.potassium), isTrue);
        for (final row in table.rows.values) {
          final q = PortionQuestion.parse(
            '${row.label} in 83 g of raw $name',
            null,
            'en',
          );
          expect(
            q?.answer(data),
            contains('${row.label} ≈ ${row.value}'),
            reason: name,
          );
        }
      }
    },
  );

  test(
    'every raw name resolves to its own data, units and reference',
    () async {
      final rows = await _records('nutrition');
      final sodium = await _records('sodium');
      final potassium = await _records('potassium');
      final fiber = await _records('fiber');
      final reference = await Nutrition.load();
      final checked = <int>{};
      for (final entry in rows.entries) {
        final row = entry.value as List;
        if (row[1] != true) continue;
        final food = entry.key;
        final id = row.first as int;
        checked.add(id);
        final fields = <String, num?>{
          'Energy': row[2],
          'Protein': row[3],
          'Carbs': row[4],
          'Fat': row[5],
          'Fiber': fiber['$id'],
          'Sodium': sodium['$id'],
          'Potassium': potassium['$id'],
        };
        for (final field in fields.entries) {
          final label = field.key;
          final grams = 17 + id % 219;
          final input = '$label in $grams g of raw $food';
          final question = PortionQuestion.parse(input, null, 'en');
          expect(question?.grams, grams, reason: input);
          final answer = question!.answer(reference);
          if (field.value == null) {
            expect(answer, isNull, reason: input);
            continue;
          }
          expect(answer, contains('USDA FDC $id'), reason: input);
          final unit = switch (label) {
            'Energy' => 'kcal',
            'Sodium' || 'Potassium' => 'mg',
            _ => 'g',
          };
          final line = answer!.split('\n')[1];
          expect(line, startsWith('$label ≈ '), reason: input);
          expect(line, endsWith(' $unit'), reason: input);
          final displayed = line.split(' ')[2];
          final expected = field.value! * grams / 100;
          if (displayed == '<0.01') {
            expect(
              expected,
              allOf(greaterThan(0), lessThan(.01)),
              reason: input,
            );
          } else {
            expect(
              double.parse(displayed),
              closeTo(expected, .005001),
              reason: input,
            );
          }
        }
      }
      expect(checked.length, greaterThanOrEqualTo(143));
    },
  );

  test(
    'invalid and missing weights never produce a food calculation',
    () async {
      final rows = await _records('nutrition');
      final reference = await Nutrition.load();
      for (final entry in rows.entries) {
        final food = entry.key;
        if (entry.value[1] != true) {
          final portion = PortionQuestion.parse(
            'Calories in 97g $food',
            null,
            'en',
          );
          expect(portion?.answer(reference), isNull, reason: food);
          continue;
        }
        final input = 'Calories in raw $food';
        final pending = PortionQuestion.unweighedRequest(input, 'en');
        expect(pending, isNotNull, reason: input);
        expect(pending!.prompt, isNot(contains('kcal')), reason: input);
        expect(
          reference.lookup(pending.food)?.id,
          entry.value[0],
          reason: input,
        );
        for (final value in [
          '0 g',
          '-25g',
          '5001g',
          '12.5g',
          '40g or 41g',
          '56',
        ]) {
          expect(pending.complete(value), isNull, reason: '$input $value');
          final question = PortionQuestion.parse(
            'Calories in $value of raw $food',
            null,
            'en',
          );
          expect(question?.answer(reference), isNull, reason: '$input $value');
        }
      }
    },
  );
}
