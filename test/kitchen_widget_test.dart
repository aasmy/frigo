import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/inventory_item.dart';
import 'package:pantry_ai/core/services/kitchen_widget.dart';

InventoryItem food(
  String name,
  DateTime? end, {
  StorageLocation location = StorageLocation.fridge,
  FreshnessStatus? manual,
}) => InventoryItem(
  id: name,
  name: name,
  quantity: 1,
  unit: '',
  category: FoodCategory.produce,
  purchaseDate: DateTime(2026, 12, 24),
  storageLocation: location,
  estimatedExpirationDate: end,
  manualStatus: manual,
);

void main() {
  final end = DateTime(2027, 1, 1, 23, 59);
  test('widget covers exactly three calendar days across New Year', () {
    final days = kitchenSchedule([food('Mint', end)]);
    expect(
      days.keys,
      unorderedEquals(['2026-12-30', '2026-12-31', '2027-01-01']),
    );
    expect(days['2027-01-01'], {'count': 1, 'names': 'Mint'});
  });
  test('clearing, freezing and removing a date remove reminders', () {
    expect(kitchenSchedule([]), isEmpty);
    expect(
      kitchenSchedule([
        food('Ice', end, location: StorageLocation.freezer),
        food('Berries', end, manual: FreshnessStatus.frozen),
        food('Rice', null),
      ]),
      isEmpty,
    );
  });
  test('count includes hidden names and earliest estimates come first', () {
    final days = kitchenSchedule([
      food('Apples', end),
      food('Pears', end),
      food('Kale', DateTime(2026, 12, 31)),
      food('Lime', DateTime(2026, 12, 30)),
    ]);
    final day = days['2026-12-30']!;
    expect(day['count'], 4);
    expect(day['names'], startsWith('Lime · Kale · '));
    expect((day['names'] as String).split(' · '), hasLength(3));
  });
  test('long labels keep whole characters', () {
    final days = kitchenSchedule([food('👩🏽‍🍳' * 50, end)]);
    expect(days['2027-01-01']!['names'], '👩🏽‍🍳' * 40);
  });
}
