import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/inventory_item.dart';
import 'package:pantry_ai/core/services/notifications/notification_service.dart';
import 'package:pantry_ai/core/utils/formatting.dart';
import 'package:pantry_ai/features/inventory/item_draft.dart';

void main() {
  test('frozen and past-estimate food stays out of use-soon reminders', () {
    final now = DateTime.now();
    final food = InventoryItem(
      id: 'b',
      name: 'Spinach',
      category: FoodCategory.produce,
      quantity: 1,
      unit: 'bag',
      storageLocation: StorageLocation.fridge,
      purchaseDate: now,
      estimatedExpirationDate: now,
    );
    final excluded = [
      food.copyWith(storageLocation: StorageLocation.freezer),
      food.copyWith(
        estimatedExpirationDate: now.subtract(const Duration(days: 2)),
      ),
    ];
    expect(NotificationCopy.expirySummary(excluded), isNull);
    expect(NotificationCopy.cookIdea(excluded), isNot(contains('spinach')));
    expect(NotificationCopy.expirySummary([food]), contains('spinach'));
  });
  test(
    'a replacement name drops stale suggestions without rewriting the label',
    () {
      final draft = ItemDraft(null)..rename('  Baby spinach  ');
      expect(draft.name, 'Baby spinach');
      expect(draft.category, FoodCategory.produce);
      expect(draft.storage, StorageLocation.fridge);
      draft.rename('Za');
      expect(draft.category, FoodCategory.other);
      expect(draft.storage, StorageLocation.pantry);
      expect(draft.unit, 'piece');
    },
  );
  test('manual choices survive later name changes', () {
    final draft = ItemDraft(null)
      ..chosenUnit = 'jar'
      ..chosenCategory = FoodCategory.snacks
      ..chosenStorage = StorageLocation.counter
      ..rename('Milk');
    expect(draft.category, FoodCategory.snacks);
    expect(draft.storage, StorageLocation.counter);
    expect(draft.unit, 'jar');
    expect(draft.name, 'Milk');
  });
  test(
    'moving out of the freezer replaces the long estimate from purchase',
    () {
      final start = DateTime(2026, 1, 1);
      final frozen = InventoryItem(
        id: 'a',
        name: 'Milk',
        category: FoodCategory.dairy,
        unit: 'L',
        quantity: 1,
        storageLocation: StorageLocation.freezer,
        purchaseDate: start,
        estimatedExpirationDate: DateTime(2026, 5, 1),
      );
      final draft = ItemDraft(frozen);
      final today = DateTime(2026, 1, 3);
      expect(draft.estimate(today), frozen.estimatedExpirationDate);
      draft.chosenStorage = StorageLocation.fridge;
      expect(draft.estimate(today), DateTime(2026, 1, 9));
    },
  );
  test(
    'amounts accept decimal commas and reject nonpositive and invalid input',
    () {
      expect(ItemDraft.amount(' 0,25 '), .25);
      expect(ItemDraft.amount('.5'), .5);
      expect(ItemDraft.amount('١٫٥'), 1.5);
      expect(ItemDraft.amount('۰,۲۵'), .25);
      expect(ItemDraft.amount('١٫٢٫٣'), isNull);
      expect(ItemDraft.amount('٠'), isNull);
      for (final input in [
        '',
        '0',
        '-3',
        '.',
        'NaN',
        'Infinity',
        '1e999',
        '1,0.5',
      ]) {
        expect(ItemDraft.amount(input), isNull);
      }
      expect(Fmt.quantity(.25, 'bag'), '0.25 bag');
      expect(Fmt.quantity(.005, 'kg'), '0.005 kg');
      expect(Fmt.quantity(100, 'g'), '100 g');
      expect(Fmt.quantity(0, ''), '0');
    },
  );
}
