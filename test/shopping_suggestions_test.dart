import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/config/demo_data.dart';
import 'package:pantry_ai/core/services/shopping/shopping_suggestions.dart';

void main() {
  test('an empty kitchen does not imply a list of missing staples', () {
    final suggestions = ShoppingSuggestionEngine.compute(
      inventory: const [],
      alreadyListed: const {},
    );
    expect(suggestions, isEmpty);
  });

  test('a stocked kitchen still suggests items missing from the list', () {
    final inventory = DemoData.inventory();
    final first = ShoppingSuggestionEngine.compute(
      inventory: inventory,
      alreadyListed: const {},
    ).first;
    final remaining = ShoppingSuggestionEngine.compute(
      inventory: inventory,
      alreadyListed: {first.name.toLowerCase()},
    );
    expect(remaining, isNotEmpty);
    expect(remaining.map((s) => s.name), isNot(contains(first.name)));
  });
}
