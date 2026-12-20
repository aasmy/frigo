import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/features/assistant/qualitative_reply.dart';

void main() {
  final data =
      jsonDecode(File('test/fixtures/qualitative_chat.json').readAsStringSync())
          as Map<String, dynamic>;
  for (final language in ['ar', 'en']) {
    for (final category in ['block', 'allow']) {
      final examples = data[language][category] as List;
      for (final (index, text) in examples.indexed) {
        test('$language quantitative advice $category $index', () {
          expect(
            hasUnverifiedQuantity(text as String),
            category == 'block',
            reason: text,
          );
        });
      }
    }
  }
}
