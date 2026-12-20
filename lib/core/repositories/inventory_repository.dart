import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../config/demo_data.dart';
import '../models/enums.dart';
import '../models/inventory_item.dart';
import '../models/receipt.dart';
import '../models/receipt_item.dart';
import '../providers/service_providers.dart';
import '../services/ai/ai_service.dart';
import '../services/expiration/expiration_estimator.dart';
import '../services/images/image_resolver.dart';
import '../services/local_store.dart';
import '../services/recipes/ingredients.dart';

/// Owns the kitchen inventory: the offline cache and every
/// mutation (manual add, receipt import, cooking deductions).
class InventoryNotifier extends Notifier<List<InventoryItem>> {
  late final LocalStore _store;
  final _uuid = const Uuid();
  int _imageBatch = 0;

  @override
  List<InventoryItem> build() {
    _store = ref.watch(localStoreProvider);
    final raw = _store.readList(LocalStore.kInventory);
    final batch = ++_imageBatch;
    ref.onDispose(() => _imageBatch++);
    Future.microtask(() => _backfillImages(batch));
    return List.unmodifiable(raw.map(InventoryItem.fromJson));
  }

  /// Make sure every item ends up with a photo: resolve one for anything that
  /// still has `imageUrl == null` and persist it.
  Future<void> _backfillImages(int batch) async {
    if (batch != _imageBatch) return;
    final missing = state.where((i) => i.imageUrl == null).toList();
    if (missing.isEmpty) return;
    for (final item in missing) {
      if (byId(item.id)?.displayName != item.displayName) continue;
      final url = await ImageResolver.instance.resolve(item.displayName);
      if (batch != _imageBatch) return;
      if (url == null) continue;
      final idx = state.indexWhere((e) => e.id == item.id);
      if (idx == -1 ||
          state[idx].displayName != item.displayName ||
          state[idx].imageUrl != null) {
        continue;
      }
      final next = [...state];
      next[idx] = next[idx].copyWith(imageUrl: url);
      _write(next);
    }
  }

  void _write(List<InventoryItem> items) {
    state = List.unmodifiable(items);
    _store.writeList(
      LocalStore.kInventory,
      items.map((e) => e.toJson()).toList(),
    );
  }

  /// Freshness depends on the calendar even when no items were edited.
  void refreshDates() => ref.notifyListeners();

  // --- reads ---------------------------------------------------------------
  InventoryItem? byId(String id) => state.firstWhereOrNull((e) => e.id == id);

  List<InventoryItem> get useSoon => state
      .where(
        (i) =>
            i.status == FreshnessStatus.useSoon ||
            i.status == FreshnessStatus.expired,
      )
      .sorted(
        (a, b) => (a.daysUntilExpiration ?? 999).compareTo(
          b.daysUntilExpiration ?? 999,
        ),
      );

  /// A receipt and a kitchen label can name the same food in different
  /// languages. A variety can match a plain name, but not another variety.
  List<InventoryItem> matching(String name) {
    final key = shoppingKey(name);
    if (key.isEmpty) return const [];
    final supplies = suppliedIngredients(key).toSet();
    return state.where((item) {
      if (item.status == FreshnessStatus.expired) return false;
      final stored = shoppingKey(item.displayName);
      return stored == key ||
          supplies.contains(stored) ||
          suppliedIngredients(stored).contains(key);
    }).toList();
  }

  /// Prefer the soonest dated usable lot and keep the same lot from being deducted
  /// twice when a recipe lists the same ingredient in two steps.
  List<InventoryItem> forCooking(Iterable<String> ingredients) {
    final seen = <String>{};
    final result = <InventoryItem>[];
    for (final ingredient in ingredients) {
      final key = recipeFoodKey(ingredient);
      if (key.isEmpty) continue;
      final candidates = state
          .where(
            (item) =>
                item.status != FreshnessStatus.expired &&
                suppliedIngredients(item.displayName).contains(key),
          )
          .toList();
      int order(InventoryItem item) => item.status == FreshnessStatus.frozen
          ? 1000000
          : item.daysUntilExpiration ?? 999999;
      candidates.sort((a, b) {
        final byDate = order(a).compareTo(order(b));
        if (byDate != 0) return byDate;
        final exactA = ingredientKey(a.displayName) == key;
        final exactB = ingredientKey(b.displayName) == key;
        if (exactA != exactB) return exactA ? -1 : 1;
        return a.purchaseDate.compareTo(b.purchaseDate);
      });
      if (candidates.isNotEmpty && seen.add(candidates.first.id)) {
        result.add(candidates.first);
      }
    }
    return result;
  }

  // --- mutations ---------------------------------------------------------------
  void addItem(InventoryItem item) => _write([item, ...state]);

  void updateItem(InventoryItem item) => _write(
    state
        .map(
          (e) => e.id == item.id ? item.copyWith(updatedAt: DateTime.now()) : e,
        )
        .toList(),
  );

  void removeItem(String id) => _write(state.where((e) => e.id != id).toList());

  /// Saving a reviewed receipt never waits on a remote lookup. The image
  /// widget resolves catalog misses when the new items become visible.
  Future<Set<String>> addFromReceipt(Receipt receipt) async {
    final ai = ref.read(localAiProvider);
    final rows = receipt.items.where((i) => i.included && i.isFood).toList();
    final additions = <InventoryItem>[];

    for (final row in rows) {
      final estimate =
          needsCanLabel(row.normalizedName) ||
              ExpirationEstimator.unchilledMeat(
                row.category,
                row.effectiveStorage,
              )
          ? null
          : await _estimateFor(ai, row, receipt.purchaseDate);
      additions.add(
        InventoryItem(
          id: _uuid.v4(),
          name: row.rawName,
          normalizedName: row.normalizedName,
          category: row.category,
          quantity: row.quantity,
          quantityKnown: row.quantityKnown,
          unit: row.unit,
          storageLocation: row.effectiveStorage,
          purchaseDate: receipt.purchaseDate,
          packageDate: row.packageDate,
          estimatedExpirationDate: estimate == null
              ? null
              : ExpirationEstimator.expirationDate(
                  purchaseDate: receipt.purchaseDate,
                  estimatedDays: estimate,
                ),
          receiptId: receipt.id,
          imageUrl: ImageResolver.instance.quick(row.normalizedName),
          manualStatus: row.effectiveStorage == StorageLocation.freezer
              ? FreshnessStatus.frozen
              : null,
        ),
      );
    }

    _write([...additions, ...state]);
    return Set.unmodifiable(additions.map((item) => item.id));
  }

  /// Undo only the exact batch from the success screen. Another receipt may
  /// have the same merchant, date and ingredients.
  void undoImport(String receiptId, Set<String> addedIds) {
    _write([
      for (final item in state)
        if (item.receiptId != receiptId || !addedIds.contains(item.id)) item,
    ]);
  }

  Future<int> _estimateFor(
    AiService ai,
    ReceiptItem row,
    DateTime purchaseDate,
  ) async {
    try {
      final e = await ai.estimateShelfLife(
        productName: row.normalizedName,
        category: row.category,
        purchaseDate: purchaseDate,
        storage: row.effectiveStorage,
      );
      return e.estimatedDays;
    } on AiException {
      return ExpirationEstimator.estimate(
        name: row.normalizedName,
        category: row.category,
        storage: row.effectiveStorage,
      ).estimatedDays;
    }
  }

  // A move today must not hide an earlier warning and put the item back
  // into recipe suggestions. Recheck on save in case the date rolled over.
  bool canMoveToFreezer(InventoryItem item) =>
      item.status != FreshnessStatus.frozen &&
      item.status != FreshnessStatus.expired;

  InventoryItem _frozen(InventoryItem item) => item.copyWith(
    storageLocation: StorageLocation.freezer,
    manualStatus: FreshnessStatus.frozen,
  );

  bool moveToFreezer(String id) {
    final item = byId(id);
    if (item == null || !canMoveToFreezer(item)) return false;
    updateItem(_frozen(item));
    return true;
  }

  /// Returns a single-use undo. Later edits to a portion take precedence.
  void Function() applyConsumption(List<ConsumptionChange> changes) {
    final before = state;
    final next = [...before];
    for (final change in changes) {
      final idx = next.indexWhere((e) => e.id == change.itemId);
      if (idx == -1) continue;
      final item = next[idx];
      switch (change.action) {
        case ConsumptionAction.usedAll:
        case ConsumptionAction.threwAway:
          next.removeAt(idx);
        case ConsumptionAction.stillHaveIt:
          break;
        case ConsumptionAction.froze:
          if (canMoveToFreezer(item)) next[idx] = _frozen(item);
        case ConsumptionAction.usedSome:
          final remaining = change.remainingQuantity;
          if (!item.quantityKnown ||
              remaining == null ||
              !remaining.isFinite ||
              remaining < 0 ||
              remaining >= item.quantity) {
            continue;
          }
          if (remaining <= 0) {
            next.removeAt(idx);
          } else {
            next[idx] = item.copyWith(quantity: remaining);
          }
      }
    }
    final touched = changes.map((change) => change.itemId).toSet();
    if (touched.isNotEmpty) _write(next);
    var restored = false;
    return () {
      if (restored || touched.isEmpty) return;
      restored = true;
      final updated = [...state];
      for (final (index, original) in before.indexed) {
        if (!touched.contains(original.id)) continue;
        final expected = next.firstWhereOrNull((i) => i.id == original.id);
        final current = byId(original.id);
        if (!identical(current, expected)) continue;
        if (current == null) {
          updated.insert(index.clamp(0, updated.length), original);
        } else {
          updated[updated.indexOf(current)] = original;
        }
      }
      _write(updated);
    };
  }

  Future<void> clear() {
    _imageBatch++;
    _write([]);
    return ImageResolver.instance.clearLookups();
  }

  void resetToDemo() {
    final seeded = DemoData.inventory();
    _write(seeded);
  }
}

class ConsumptionChange {
  const ConsumptionChange({
    required this.itemId,
    required this.action,
    this.remainingQuantity,
  });

  final String itemId;
  final ConsumptionAction action;
  final double? remainingQuantity;
}

final inventoryProvider =
    NotifierProvider<InventoryNotifier, List<InventoryItem>>(
      InventoryNotifier.new,
    );

/// Convenience: items that need attention, already sorted.
final useSoonProvider = Provider<List<InventoryItem>>((ref) {
  ref.watch(inventoryProvider);
  return ref.read(inventoryProvider.notifier).useSoon;
});
