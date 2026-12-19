import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/inventory_item.dart';
import 'package:pantry_ai/core/services/use_soon_calendar.dart';

void main() {
  final food = InventoryItem(
    id: 'a',
    name: 'Milk',
    category: FoodCategory.dairy,
    unit: 'L',
    quantity: 1,
    storageLocation: StorageLocation.fridge,
    purchaseDate: DateTime(2026, 12, 30),
    estimatedExpirationDate: DateTime(2027, 1, 6),
  );

  test(
    'package date survives edits and can be cleared without losing the estimate',
    () {
      final dated = food.copyWith(packageDate: DateTime(2027, 1, 1));
      final saved = InventoryItem.fromJson(
        dated.copyWith(quantity: .5).toJson(),
      );
      expect(saved.trackedDate, DateTime(2027, 1, 1));
      expect(saved.statusOn(DateTime(2026, 12, 31)), FreshnessStatus.useSoon);
      expect(saved.statusOn(DateTime(2027, 1, 2)), FreshnessStatus.expired);
      final cleared = saved.copyWith(packageDate: null);
      expect(cleared.toJson(), isNot(contains('package_date')));
      expect(
        InventoryItem.fromJson(cleared.toJson()).trackedDate,
        food.estimatedExpirationDate,
      );
      expect(cleared.statusOn(DateTime(2027, 1, 2)), FreshnessStatus.fresh);
    },
  );

  test('widget and reminder dates move together and pause in the freezer', () {
    final dated = food.copyWith(packageDate: DateTime(2027, 1, 1));
    final calendar = useSoonCalendar([dated]);
    expect(
      calendar.keys,
      unorderedEquals([
        DateTime.utc(2026, 12, 30),
        DateTime.utc(2026, 12, 31),
        DateTime.utc(2027, 1, 1),
      ]),
    );
    final frozen = dated.copyWith(storageLocation: StorageLocation.freezer);
    expect(useSoonCalendar([frozen]), isEmpty);
    expect(frozen.statusOn(DateTime(2027, 1, 1)), FreshnessStatus.frozen);
    expect(frozen.packageDate, dated.packageDate);
  });
}
