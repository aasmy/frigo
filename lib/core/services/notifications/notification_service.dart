import '../../../l10n/strings.dart';
import '../../models/enums.dart';
import '../../models/inventory_item.dart';
import '../../models/user_preferences.dart';
import '../use_soon_calendar.dart';

typedef Reminder = ({DateTime when, bool dinner, String body});

abstract interface class NotificationService {
  Future<bool> requestPermission();
  Future<void> replace(List<Reminder> reminders, AppLocalizations strings);
}

class NotificationCopy {
  const NotificationCopy(this.strings);
  final AppLocalizations strings;

  String? expirySummary(List<InventoryItem> inventory) => _summary(
    inventory.where((item) => item.status == FreshnessStatus.useSoon).toList(),
  );

  String? _summary(List<InventoryItem> soon) {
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

  String cookIdea(List<InventoryItem> inventory) => _dinner(
    inventory.where((item) => item.status == FreshnessStatus.useSoon),
  );

  String _dinner(Iterable<InventoryItem> items) {
    final names = items.take(2).map((i) => strings.productName(i.displayName));
    if (names.isEmpty) return strings.dinnerReminder;
    return strings.dinnerWith(names.join(strings.foodSeparator));
  }

  // Keep at most 60 one-off requests. A date-specific message must never
  // repeat after its groceries leave the use-soon window.
  List<Reminder> plan(
    List<InventoryItem> inventory,
    UserPreferences prefs,
    DateTime now,
  ) {
    if (inventory.isEmpty ||
        (!prefs.dailyCookIdea && !prefs.expiryNotifications)) {
      return const [];
    }
    final days = useSoonCalendar(inventory);
    final result = <Reminder>[];
    if (prefs.expiryNotifications) {
      final dates = days.keys.toList()..sort();
      for (final date in dates) {
        final when = DateTime(date.year, date.month, date.day, 17, 30);
        if (!when.isAfter(now)) continue;
        result.add((when: when, dinner: false, body: _summary(days[date]!)!));
        if (result.length == 30) break;
      }
    }
    if (prefs.dailyCookIdea) {
      final start = now.hour >= 18 ? 1 : 0;
      for (var i = start; i < start + 30; i++) {
        final when = DateTime(now.year, now.month, now.day + i, 18);
        final day = DateTime.utc(when.year, when.month, when.day);
        final soon = days[day] ?? const <InventoryItem>[];
        if (soon.isEmpty &&
            !inventory.any(
              (item) => item.statusOn(when) != FreshnessStatus.expired,
            )) {
          break;
        }
        result.add((when: when, dinner: true, body: _dinner(soon)));
      }
    }
    return result;
  }
}
