import 'package:collection/collection.dart';

import '../../models/enums.dart';
import '../../models/inventory_item.dart';
import '../../models/receipt.dart';
import '../recipes/ingredients.dart';

class ShoppingSuggestion {
  const ShoppingSuggestion(this.name, this.reason);
  final String name;
  final ShoppingReason reason;
}

sealed class ShoppingReason {
  const ShoppingReason();
}

class RepeatPurchase extends ShoppingReason {
  const RepeatPurchase(this.interval, this.elapsed);
  final int interval;
  final int elapsed;
}

class PastEstimate extends ShoppingReason {
  const PastEstimate(this.days);
  final int days;
}

class UseSoon extends ShoppingReason {
  const UseSoon(this.item, this.days);
  final InventoryItem item;
  final int days;
}

class LowStock extends ShoppingReason {
  const LowStock(this.item);
  final InventoryItem item;
}

/// Missing from the kitchen is not evidence that someone buys a particular food.
class ShoppingSuggestionEngine {
  const ShoppingSuggestionEngine._();

  static const limit = 3;
  static const _singleUnits = {
    'piece',
    'pieces',
    'bulb',
    'head',
    'slice',
    'slices',
  };

  static List<ShoppingSuggestion> compute({
    required List<InventoryItem> inventory,
    required Set<String> alreadyListed,
    List<Receipt> receipts = const [],
    DateTime? now,
  }) {
    if (inventory.isEmpty) return const [];
    final seen = alreadyListed.map(shoppingKey).toSet();
    final stock = groupBy(inventory, (i) => shoppingKey(i.displayName));
    final suggestions = <ShoppingSuggestion>[];
    void add(String name, ShoppingReason reason) {
      if (suggestions.length < limit &&
          name.trim().isNotEmpty &&
          seen.add(shoppingKey(name))) {
        suggestions.add(ShoppingSuggestion(name.trim(), reason));
      }
    }

    // Three separate grocery trips give two intervals to compare. Require
    // a recent, consistent pattern before mentioning a repeat purchase.
    int day(DateTime d) => DateTime.utc(
      d.year,
      d.month,
      d.day,
    ).difference(DateTime.utc(1970)).inDays;
    final today = day(now ?? DateTime.now());
    final trips = <String, Set<int>>{};
    final names = <String, String>{};
    for (final receipt in receipts) {
      final bought = day(receipt.purchaseDate);
      if (bought > today || today - bought > 190) continue;
      for (final row in receipt.items) {
        if (!row.included || !row.isFood) continue;
        final key = shoppingKey(row.normalizedName);
        if (stock.containsKey(key) || seen.contains(key)) continue;
        (trips[key] ??= {}).add(bought);
        names[key] = row.normalizedName;
      }
    }
    for (final entry in trips.entries) {
      if (entry.value.length < 3) continue;
      final dates = entry.value.sorted((a, b) => b.compareTo(a));
      final interval = dates[0] - dates[1];
      final previous = dates[1] - dates[2];
      final elapsed = today - dates.first;
      if (interval < 3 ||
          interval > 60 ||
          (interval - previous).abs() > 2 ||
          elapsed < interval - 1 ||
          elapsed > interval + 4) {
        continue;
      }
      add(names[entry.key]!, RepeatPurchase(interval, elapsed));
    }

    // Never suggest replacing an older batch while a second one is in stock.
    final singles = stock.values
        .where((items) => items.length == 1)
        .map((items) => items.single)
        .where((i) => i.status != FreshnessStatus.frozen && i.quantity > 0)
        .sortedBy<num>((i) => i.daysUntilExpiration ?? double.infinity);
    for (final item in singles) {
      final days = item.daysUntilExpiration;
      if (item.status == FreshnessStatus.expired && days != null && days < 0) {
        add(item.displayName, PastEstimate(-days));
      } else if (item.status == FreshnessStatus.useSoon &&
          days != null &&
          item.quantityKnown &&
          item.quantity <= 1) {
        add(item.displayName, UseSoon(item, days));
      } else if (item.quantityKnown &&
          item.quantity <= 1 &&
          _singleUnits.contains(item.unit.trim().toLowerCase())) {
        add(item.displayName, LowStock(item));
      }
    }
    return suggestions;
  }
}
