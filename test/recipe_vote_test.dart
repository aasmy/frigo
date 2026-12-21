import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../routing/recipe_subject.dart';
import '../routing/recipe_vote.dart';

void main() {
  final dish = (
    id: 'soup',
    title: 'Tomato soup',
    ingredients: ['tomatoes', 'olive oil', 'onion'],
  );
  final menu = RecipeSubjects([
    dish,
    (id: 'toast', title: 'Avocado egg toast', ingredients: ['eggs', 'avocado']),
  ]);
  Map<String, Object> sample() => {
    'version': 1,
    'scale': 0.1,
    'threshold': 0.8,
    'words': [
      'how',
      'to',
      'show',
      'me',
      'make',
      'with',
      'you',
      'i',
      'can',
      'teach',
      'and',
      'using',
      'never',
    ],
    'weights': {
      'make': 50,
      'show me': 20,
      '> with': 1,
      '@dish with @product': 3,
    },
  };
  test('a whole recipe and its own products must be unambiguous', () {
    final match = menu.mask('Show me how to make tomato soup with olive oil.');
    expect(match?.dish, 'soup');
    expect(match?.tokens, [
      'show',
      'me',
      'how',
      'to',
      'make',
      '@dish',
      'with',
      '@product',
    ]);
    expect(menu.mask('Make tomato soup with garlic oil')?.tokens, [
      'make',
      '@dish',
      'with',
      'garlic',
      'oil',
    ]);
    for (final q in [
      'Make soup with onions',
      '',
      'tomato soup with avocado egg toast',
      'Will tomato soup be good with tomato soup?',
      'tomato soup with 42 grams of onions',
      'Show me tomato soup. Now order it.',
      'tomato soup' * 30,
    ]) {
      expect(menu.mask(q), isNull, reason: q);
    }
    expect(() => RecipeSubjects([dish, dish]), throwsFormatException);
  });

  test('a high score cannot override an offer, denial or unknown product', () {
    final table = RecipeVote.decode(jsonEncode(sample()));
    final result = table.evaluate(
      menu,
      'Show me how to make tomato soup with olive oil.',
    );
    expect(result?.accepted, isTrue);
    expect(result?.score, closeTo(0.9993891206, 1e-8));
    for (final text in [
      'I can teach you how to make tomato soup.',
      'We would love to show a beginner how to make tomato soup.',
      'May I describe how to make tomato soup?',
      'Never make tomato soup.',
      'Make tomato soup with onion olive oil.',
      'Make tomato soup with onion powder.',
      'Make tomato soup with eggs.',
    ]) {
      final decision = table.evaluate(menu, text);
      expect(decision?.score, greaterThan(0.9));
      expect(decision?.accepted, isFalse, reason: text);
    }
    expect(table.evaluate(menu, 'Make soup'), isNull);
  });

  test('missing, malformed and oversized score tables are rejected', () {
    final cases = [
      '',
      '{}',
      '[]',
      'null',
      '{',
      ' ' * (RecipeVote.maxLength + 1),
      for (final changes in <Map<String, Object?>>[
        {'version': 2},
        {
          'words': ['make', 'make'],
        },
        {
          'words': ['@dish'],
        },
        {'scale': 0},
        {'threshold': 0.7},
        {'threshold': null},
        {'weights': {}},
        {
          'weights': {'make': 128},
        },
        {
          'weights': {'make': -128},
        },
        {
          'weights': {'make': 1.5},
        },
        {
          'weights': {'not a legal feature': 12},
        },
        {'unexpected': 'text'},
      ])
        jsonEncode({...sample(), ...changes}),
      jsonEncode(sample()).replaceFirst('{', '{"version":1,'),
    ];
    for (final data in cases) {
      expect(() => RecipeVote.decode(data), throwsFormatException);
    }
  });
}
