import '../../../l10n/strings.dart';
import '../../models/enums.dart';
import '../../models/inventory_item.dart';

abstract interface class NotificationService {
  Future<bool> requestPermission();
  Future<void> scheduleExpirySummary(String body, AppLocalizations strings);
  Future<void> scheduleDailyCookIdea(String body, AppLocalizations strings);
  Future<void> cancelExpirySummary();
  Future<void> cancelDailyCookIdea();
  Future<void> cancelAll();
}

class NotificationCopy {
  const NotificationCopy(this.strings);
  final AppLocalizations strings;

  String? expirySummary(List<InventoryItem> inventory) {
    final soon = inventory
        .where((i) => i.status == FreshnessStatus.useSoon)
        .toList();
    if (soon.isEmpty) return null;
    if (soon.length == 1) {
      return strings.singleReminder(
        strings.productName(soon.first.displayName),
      );
    }
    if (soon.every((i) => i.storageLocation == StorageLocation.fridge)) {
      return strings.fridgeReminder(soon.length);
    }
    return strings.kitchenReminder(soon.length);
  }

  String cookIdea(List<InventoryItem> inventory) {
    final soon = inventory
        .where((i) => i.status == FreshnessStatus.useSoon)
        .map((i) => strings.productName(i.displayName))
        .take(2)
        .toList();
    if (soon.isEmpty) return strings.dinnerReminder;
    return strings.dinnerWith(soon.join(strings.foodSeparator));
  }
}
