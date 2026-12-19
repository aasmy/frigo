import '../models/enums.dart';
import '../models/inventory_item.dart';

/// UTC midnight is a calendar key only. Delivery uses the device's wall clock.
Map<DateTime, List<InventoryItem>> useSoonCalendar(List<InventoryItem> items) {
  final sorted =
      items
          .where(
            (item) =>
                item.estimatedExpirationDate != null &&
                item.storageLocation != StorageLocation.freezer &&
                (item.manualStatus == null ||
                    item.manualStatus == FreshnessStatus.useSoon),
          )
          .toList()
        ..sort(
          (a, b) =>
              a.estimatedExpirationDate!.compareTo(b.estimatedExpirationDate!),
        );
  final days = <DateTime, List<InventoryItem>>{};
  for (final item in sorted) {
    final end = item.estimatedExpirationDate!;
    for (var offset = 0; offset <= 2; offset++) {
      final day = DateTime.utc(end.year, end.month, end.day - offset);
      (days[day] ??= []).add(item);
    }
  }
  return days;
}
