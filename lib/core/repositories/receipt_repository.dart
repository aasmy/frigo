import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/receipt.dart';
import '../providers/service_providers.dart';
import '../services/local_store.dart';
import '../services/receipt_photos.dart';

/// Stores confirmed receipts for the history screen.
class ReceiptNotifier extends Notifier<List<Receipt>> {
  late final LocalStore _store;

  @override
  List<Receipt> build() {
    _store = ref.watch(localStoreProvider);
    final history = _store
        .readList(LocalStore.kReceipts)
        .map(Receipt.fromJson)
        .sorted((a, b) => b.purchaseDate.compareTo(a.purchaseDate));
    ref
        .watch(receiptPhotosProvider)
        .reconcile(
          history.map((entry) => entry.imagePath).whereType<String>().toSet(),
        );
    return history;
  }

  void _write(List<Receipt> receipts) {
    final sorted = receipts.sorted(
      (a, b) => b.purchaseDate.compareTo(a.purchaseDate),
    );
    state = List.unmodifiable(sorted);
    _store.writeList(
      LocalStore.kReceipts,
      sorted.map((e) => e.toJson()).toList(),
    );
  }

  Receipt? byId(String id) => state.firstWhereOrNull((e) => e.id == id);

  void save(Receipt receipt) =>
      _write([receipt, ...state.where((e) => e.id != receipt.id)]);

  Future<void> clear() async {
    final photos = ref.read(receiptPhotosProvider);
    final removed = state;
    _write([]);
    for (final entry in removed) {
      await photos.remove(entry.imagePath);
    }
  }

  void delete(String id, {bool allowUndo = false}) {
    final entry = byId(id);
    if (entry == null) return;
    _write(state.where((e) => e.id != id).toList());
    if (!allowUndo) unawaited(finishDelete(entry));
  }

  Future<void> finishDelete(Receipt receipt) async {
    if (state.any((entry) => entry.imagePath == receipt.imagePath)) return;
    await ref.read(receiptPhotosProvider).remove(receipt.imagePath);
  }
}

final receiptsProvider = NotifierProvider<ReceiptNotifier, List<Receipt>>(
  ReceiptNotifier.new,
);
