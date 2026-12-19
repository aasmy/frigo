import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/shopping_list_item.dart';
import '../providers/service_providers.dart';
import '../services/local_store.dart';
import '../services/recipes/ingredients.dart';
import '../services/shopping/shopping_suggestions.dart';
import 'inventory_repository.dart';
import 'receipt_repository.dart';

/// A specific variety covers a generic ingredient, but never a different
/// variety. Keep the shopping key as well as the broader recipe matches.
Set<String> listedIngredients(Iterable<ShoppingListItem> items) => {
  for (final item in items)
    if (item.section == ShoppingSection.need && !item.completed) ...[
      shoppingKey(item.name),
      ...suppliedIngredients(item.name),
    ],
};

class ShoppingListNotifier extends Notifier<List<ShoppingListItem>> {
  late final LocalStore _store;
  final _uuid = const Uuid();

  @override
  List<ShoppingListItem> build() {
    _store = ref.watch(localStoreProvider);
    final raw = _store.readList(LocalStore.kShopping);
    return List.unmodifiable(raw.map(ShoppingListItem.fromJson));
  }

  void _write(List<ShoppingListItem> items) {
    state = List.unmodifiable(items);
    _store.writeList(
      LocalStore.kShopping,
      items.map((e) => e.toJson()).toList(),
    );
  }

  ShoppingListItem? _existing(String name) {
    final key = shoppingKey(name);
    return state.firstWhereOrNull((item) => shoppingKey(item.name) == key);
  }

  bool addNeed(
    String name, {
    double? quantity,
    String? unit,
    String? recipeMeasure,
  }) {
    final measure = recipeMeasure?.trim();
    final note = measure == null || measure.isEmpty ? null : measure;
    if (name.trim().isEmpty) return false;
    final existing = _existing(name);
    if (existing != null) {
      if (existing.section == ShoppingSection.need && !existing.completed) {
        return false;
      }
      _write([
        existing.copyWith(
          section: ShoppingSection.need,
          completed: false,
          quantity: quantity ?? (note == null ? existing.quantity : null),
          unit: unit ?? (note == null ? existing.unit : null),
          recipeMeasure: note,
        ),
        ...state.where((item) => item.id != existing.id),
      ]);
      return true;
    }
    _write([
      ShoppingListItem(
        id: _uuid.v4(),
        name: name.trim(),
        quantity: quantity,
        unit: unit,
        recipeMeasure: note,
        createdAt: DateTime.now(),
      ),
      ...state,
    ]);
    return true;
  }

  /// A missing measure leaves the original amount and unit intact. An empty
  /// field explicitly clears them. Keep the same row, position and checkmark.
  bool editNeed(String id, String name, {String? measure}) {
    final label = name.trim();
    final index = state.indexWhere(
      (row) => row.id == id && row.section == ShoppingSection.need,
    );
    if (label.isEmpty || index < 0) return false;
    final other = _existing(label);
    if (other != null && other.id != id) return false;
    var edited = state[index].copyWith(name: label);
    if (measure != null) {
      final note = measure.trim();
      edited = edited.copyWith(
        quantity: null,
        unit: null,
        recipeMeasure: note.isEmpty ? null : note,
      );
    }
    _write([...state]..[index] = edited);
    return true;
  }

  void addSuggestion(String name, String reason) {
    if (_existing(name) != null) return;
    _write([
      ...state,
      ShoppingListItem(
        id: _uuid.v4(),
        name: name,
        section: ShoppingSection.suggested,
        reason: reason,
        createdAt: DateTime.now(),
      ),
    ]);
  }

  void toggleComplete(String id) => _write([
    for (final i in state)
      if (i.id == id) i.copyWith(completed: !i.completed) else i,
  ]);

  void Function() remove(String id) => _removeWhere((item) => item.id == id);

  void Function() clearCompleted() => _removeWhere(
    (item) => item.section == ShoppingSection.need && item.completed,
  );

  /// Keep the prior order for rows created together. Undo only the removal,
  /// retaining any subsequent edits, additions and translated replacements.
  void Function() _removeWhere(bool Function(ShoppingListItem) matches) {
    final before = state;
    final removed = before.where(matches).toList();
    final hidden = ref.read(_dismissedProvider.notifier);
    hidden.state = {...hidden.state, ...removed.map((item) => item.name)};
    _write(before.where((item) => !matches(item)).toList());

    return () {
      final current = {for (final item in state) item.id: item};
      final names = state.map((item) => shoppingKey(item.name)).toSet();
      for (final item in removed) {
        if (names.add(shoppingKey(item.name))) {
          current.putIfAbsent(item.id, () => item);
        }
      }
      final original = [for (final item in before) ?current.remove(item.id)];
      _write([...current.values, ...original]);
    };
  }

  List<ShoppingListItem> section(ShoppingSection s) {
    final rows = state.where((item) => item.section == s).toList();
    // addNeed puts new and reopened rows first in storage. Keep that
    // order within each group even when a row was created on an older trip.
    if (s == ShoppingSection.need) {
      return [
        ...rows.where((row) => !row.completed),
        ...rows.where((row) => row.completed),
      ];
    }
    mergeSort(
      rows,
      compare: (a, b) {
        if (a.completed != b.completed) return a.completed ? 1 : -1;
        return b.createdAt.compareTo(a.createdAt);
      },
    );
    return rows;
  }
}

final shoppingListProvider =
    NotifierProvider<ShoppingListNotifier, List<ShoppingListItem>>(
      ShoppingListNotifier.new,
    );

// Keep dismissed and purchased groceries out of suggestions for this session.
final _dismissedProvider = StateProvider<Set<String>>((ref) => {});
final shoppingSuggestionsProvider = Provider<List<ShoppingSuggestion>>((ref) {
  final inventory = ref.watch(inventoryProvider);
  final list = ref.watch(shoppingListProvider);
  return ShoppingSuggestionEngine.compute(
    inventory: inventory,
    receipts: ref.watch(receiptsProvider),
    alreadyListed: {
      ...list.map((e) => e.name),
      ...ref.watch(_dismissedProvider),
    },
  );
});

final openShoppingItemsProvider = Provider<List<ShoppingListItem>>(
  (ref) => ref
      .watch(shoppingListProvider)
      .where((e) => e.section == ShoppingSection.need && !e.completed)
      .toList(),
);

final shoppingIdeasProvider = Provider<List<String>>(
  (ref) => [
    ...ref
        .watch(shoppingListProvider)
        .where((i) => i.section == ShoppingSection.suggested)
        .map((i) => i.name),
    ...ref.watch(shoppingSuggestionsProvider).map((i) => i.name),
  ].take(ShoppingSuggestionEngine.limit).toList(),
);

final shoppingNeedCountProvider = Provider<int>(
  (ref) => ref.watch(openShoppingItemsProvider).length,
);
