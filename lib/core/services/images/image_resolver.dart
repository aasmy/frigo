import 'package:flutter/foundation.dart';

import '../../config/app_config.dart';
import '../local_store.dart';
import 'ingredient_catalog.dart';

/// Resolves a *correct* photo URL for a food name — or nothing at all.
///
/// Three properties matter here, in order:
///  1. **Right** — a source only wins if it demonstrably names the same food.
///  2. **Stable** — the same name always resolves to the same URL, and results
///     are persisted, so an item never changes picture between launches.
///  3. **Consistent** — the primary source is one curated ingredient catalog,
///     so the app doesn't mix photographic styles at random.
///
/// When nothing qualifies we return `null` and the UI shows a category icon.
class ImageResolver {
  ImageResolver._();
  static final ImageResolver instance = ImageResolver._();

  final Map<String, String?> _memory = {};
  final Map<String, Future<String?>> _inFlight = {};
  LocalStore? _store;
  // Don't resolve remote pictures before the saved choice is available.
  final _online = ValueNotifier<bool>(false);
  ValueListenable<bool> get online => _online;
  bool get enabled => _online.value && AppConfig.networkImagesEnabled;
  int _generation = 0;

  /// Keep this device-level privacy choice across kitchen and profile resets.
  Future<void> setOnline(bool value) async {
    if (value == _online.value) return;
    _online.value = value;
    final store = _store;
    await Future.wait([
      if (store != null) store.setOnlinePhotos(value),
      if (!value) clearLookups(),
    ]);
  }

  /// A request started before a reset must never restore a removed food name.
  Future<void> clearLookups() async {
    _generation++;
    _inFlight.clear();
    _memory.clear();
    await _store?.clearImageLookups();
  }

  /// Called once from `main()` so resolutions survive restarts.
  void attachStore(LocalStore store) {
    if (identical(_store, store)) return;
    _generation++;
    _inFlight.clear();
    _memory.clear();
    _store = store;
    _online.value = store.onlinePhotos;
    if (!_online.value) return;
    final saved = store.readMap(LocalStore.kImageCache);
    if (saved != null) {
      // Older installations can have external article URLs in this cache.
      saved.forEach((name, value) {
        if (value is String &&
            value == IngredientCatalog.instance.imageUrl(name)) {
          _memory[name] = value;
        }
      });
    }
  }

  /// Instant, offline answer from the bundled catalog — used for first paint.
  String? quick(String rawName) {
    if (!enabled) return null;
    final key = _key(rawName);
    if (_memory.containsKey(key)) return _memory[key];
    return IngredientCatalog.instance.imageUrl(rawName);
  }

  Future<String?> resolve(String rawName) {
    if (!enabled) return Future.value(null);
    final key = _key(rawName);
    if (key.isEmpty) return Future.value(null);
    if (_memory.containsKey(key)) return Future.value(_memory[key]);
    // Collapse concurrent look-ups of the same name into one request.
    final generation = _generation;
    return _inFlight.putIfAbsent(key, () async {
      try {
        await IngredientCatalog.instance.load();
        if (generation != _generation) return null;
        final url = IngredientCatalog.instance.imageUrl(rawName);
        _remember(key, url);
        return url;
      } finally {
        if (generation == _generation) _inFlight.remove(key);
      }
    });
  }

  void _remember(String key, String? url) {
    _memory[key] = url;
    final store = _store;
    if (store == null) return;
    // Only persist positives — a miss may resolve later as the catalog grows.
    if (url == null) return;
    store.writeMap(LocalStore.kImageCache, {
      for (final e in _memory.entries)
        if (e.value != null) e.key: e.value!,
    });
  }

  String _key(String s) => s.trim().toLowerCase();
}
