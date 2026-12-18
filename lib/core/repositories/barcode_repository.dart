import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/service_providers.dart';
import '../services/barcode_reader.dart';
import '../services/local_store.dart';

/// Only remember names saved by the user, never an old quantity or expiry.
class BarcodeNames extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() {
    final saved = ref
        .watch(localStoreProvider)
        .readMap(LocalStore.kBarcodeNames);
    return Map.unmodifiable({
      if (saved != null)
        for (final entry in saved.entries)
          if (entry.value is String && productCode(entry.key) == entry.key)
            entry.key: entry.value as String,
    });
  }

  void remember(String raw, String name) {
    final code = productCode(raw);
    if (code == null || name.trim().isEmpty) return;
    _write({...state, code: name.trim()});
  }

  void clear() => _write({});

  void _write(Map<String, String> next) {
    state = Map.unmodifiable(next);
    ref.read(localStoreProvider).writeMap(LocalStore.kBarcodeNames, next);
  }
}

final barcodeNamesProvider =
    NotifierProvider<BarcodeNames, Map<String, String>>(BarcodeNames.new);
