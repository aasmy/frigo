import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/l10n/strings.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/inventory_item.dart';
import 'package:pantry_ai/core/services/ai/mock_ai_service.dart';
import 'package:pantry_ai/core/services/notifications/notification_service.dart';
import 'package:pantry_ai/core/utils/formatting.dart';
import 'package:pantry_ai/features/inventory/item_draft.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'mixed storage reminders count all items and preserve original names',
    () async {
      final food = InventoryItem(
        id: 'a',
        name: 'Baby Spinach',
        category: FoodCategory.produce,
        quantity: 1,
        unit: 'bag',
        storageLocation: StorageLocation.fridge,
        purchaseDate: DateTime.now(),
        manualStatus: FreshnessStatus.useSoon,
      );
      for (final lang in ['en', 'ar', 'es']) {
        final strings = await AppLocalizations.delegate.load(Locale(lang));
        final copy = NotificationCopy(strings);
        expect(copy.expirySummary([food]), contains('Baby Spinach'));
        expect(copy.expirySummary([food, food]), strings.fridgeReminder(2));
        expect(
          copy.expirySummary([
            food,
            food,
            food.copyWith(storageLocation: StorageLocation.counter),
          ]),
          strings.kitchenReminder(3),
        );
        expect(copy.cookIdea([]), strings.dinnerReminder);
        expect(copy.cookIdea([food]), contains('Baby Spinach'));
      }
    },
  );
  test(
    'frozen and past-estimate food stays out of use-soon reminders',
    () async {
      final copy = NotificationCopy(
        await AppLocalizations.delegate.load(const Locale('en')),
      );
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
      expect(copy.expirySummary(excluded), isNull);
      expect(copy.cookIdea(excluded), isNot(contains('Spinach')));
      expect(copy.expirySummary([food]), contains('Spinach'));
    },
  );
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
  test('translated groceries retain the typed name and the same defaults', () {
    final start = DateTime(2026, 1, 1);
    for (final names in [
      ['Milk', 'Leche', 'حَلِيب'],
      ['Chicken Breast', 'Pechuga de pollo', 'صدر دجاج'],
      ['Rice', 'Arroz', 'رز'],
      ['Spinach', 'Espinacas', 'سبانخ'],
      ['Salmon', 'Salmón', 'سلمون'],
      ['Bread', 'Pan', 'خبز'],
      ['Eggs', 'Huevos', 'بيض'],
      ['Avocado', 'Aguacate', 'أفوكادو'],
      ['Greek Yogurt', 'Yogur griego', 'زبادي يوناني'],
      ['Cheese', 'Queso', 'جبن'],
      ['Black Pepper', 'Pimienta', 'فلفل أسود'],
    ]) {
      final original = ItemDraft(null)..rename(names.first);
      expect(original.category, isNot(FoodCategory.other), reason: names.first);
      for (final name in names.skip(1)) {
        final draft = ItemDraft(null)..rename(name);
        expect(draft.name, name);
        expect(draft.category, original.category, reason: name);
        expect(draft.unit, original.unit, reason: name);
        expect(draft.storage, original.storage, reason: name);
        expect(draft.estimate(start), original.estimate(start), reason: name);
      }
    }
  });

  test('local receipt estimates use the same lookup after a rename', () async {
    final service = MockAiService(latency: Duration.zero);
    for (final label in ['Greek Yogurt', 'Yogur griego', 'زبادي يوناني']) {
      final estimate = await service.estimateShelfLife(
        productName: label,
        category: FoodCategory.dairy,
        purchaseDate: DateTime(2026),
        storage: StorageLocation.fridge,
      );
      expect(estimate.estimatedDays, 14, reason: label);
    }
    for (final name in ['Milk', 'حليب', 'Leche entera']) {
      final estimate = await service.estimateShelfLife(
        productName: name,
        category: FoodCategory.dairy,
        purchaseDate: DateTime(2026),
        storage: StorageLocation.fridge,
        opened: true,
      );
      expect(estimate.estimatedDays, 5, reason: name);
    }
  });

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
