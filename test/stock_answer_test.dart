import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/inventory_item.dart';
import 'package:pantry_ai/features/assistant/stock_answer.dart';

void main() {
  InventoryItem saved(String name, double quantity, String unit) =>
      InventoryItem(
        id: name,
        name: name,
        quantity: quantity,
        unit: unit,
        category: FoodCategory.values.first,
        storageLocation: StorageLocation.fridge,
        purchaseDate: DateTime(2026),
      );
  final lots = [
    saved('Scallions', 2, 'bunches'),
    saved(
      'Green onion',
      82,
      'g',
    ).copyWith(manualStatus: FreshnessStatus.expired),
    saved('Oat milk', 1, 'L'),
    saved('Milk', 0, 'L'),
    saved('Eggs', 3, 'piece'),
  ];
  test('separate lots retain their units and past dates', () {
    final reply = StockQuestion.parse('Do we have green onions?')!.answer(lots);
    expect(reply, contains('Scallions · 2 bunches · Fridge'));
    expect(reply, contains('Green onion · 82 g · Fridge · past date'));
    expect(reply, isNot(contains('Oat milk')));
  });
  test('no substitution or quantity guesses', () {
    for (final package in [
      'a bottle of juice',
      'a bag of kale',
      'two jars of jam',
    ]) {
      final answer = StockQuestion.parse(
        'Is there $package in the fridge?',
      )!.answer(lots);
      expect(answer, contains('couldn’t find'));
      expect(answer, isNot(contains(package)));
    }
    expect(
      StockQuestion.parse('Any milk left?')!.answer(lots),
      contains('couldn’t find'),
    );
    expect(
      StockQuestion.parse('Have we got any egg left?')!.answer(lots),
      contains('3 pieces'),
    );
    expect(
      StockQuestion.parse('Are there eggs in the pantry?')!.answer(lots),
      contains('couldn’t find'),
    );
  });
  test(
    'questions about risk, cooking or nutrients do not become stock checks',
    () {
      for (final question in [
        'Do I have enough milk for pancakes?',
        'Do I have food poisoning?',
        'Do I have high blood pressure?',
        'Is there any milk left out overnight?',
        'Is any chicken left safe to eat?',
        'Do I have an allergic reaction?',
        'How much fiber is left in broccoli?',
        'How many calories are left?',
        'Is there a recipe with rice?',
        'I have a few eggs left.',
        'Is there milk on my shopping list?',
        'Do I have eggs and butter?',
      ]) {
        expect(StockQuestion.parse(question), isNull, reason: question);
      }
    },
  );
}
