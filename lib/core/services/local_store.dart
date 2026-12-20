import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

/// Thin typed wrapper over [SharedPreferences] used as the offline cache.
///
/// Everything the app shows is readable from here without a network call;
/// a real build would additionally sync these collections to Supabase.
class LocalStore {
  LocalStore(this._prefs);

  final SharedPreferences _prefs;

  static const kInventory = 'inventory_items';
  static const kReceipts = 'receipts';
  static const kBarcodeNames = 'barcode_names';
  static const kShopping = 'shopping_list_items';
  static const kPreferences = 'user_preferences';
  static const kRecipeHistory = 'recipes_history';
  static const kImageCache = 'image_url_cache';
  static const _onlinePhotos = 'online_food_photos';

  bool get onlinePhotos => _prefs.getBool(_onlinePhotos) ?? false;
  Future<void> setOnlinePhotos(bool value) =>
      _prefs.setBool(_onlinePhotos, value);
  static const kEntitlements = 'entitlements';
  static const _pendingReceipt = 'pending_receipt_source';

  String? get pendingReceipt => _prefs.getString(_pendingReceipt);

  Future<void> setPendingReceipt(String? source) => source == null
      ? _prefs.remove(_pendingReceipt)
      : _prefs.setString(_pendingReceipt, source);

  /// Random per install, independent of advertising and hardware identifiers.
  String get installId {
    const key = 'api_install_id';
    final saved = _prefs.getString(key);
    if (saved != null) return saved;
    final id = const Uuid().v4();
    _prefs.setString(key, id);
    return id;
  }

  List<Map<String, dynamic>> readList(String key) {
    final raw = _prefs.getString(key);
    if (raw == null || raw.isEmpty) return [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return [];
    return decoded.cast<Map<String, dynamic>>();
  }

  Future<void> writeList(String key, List<Map<String, dynamic>> value) =>
      _prefs.setString(key, jsonEncode(value));

  Map<String, dynamic>? readMap(String key) {
    final raw = _prefs.getString(key);
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    return decoded is Map<String, dynamic> ? decoded : null;
  }

  Future<void> writeMap(String key, Map<String, dynamic> value) =>
      _prefs.setString(key, jsonEncode(value));

  Future<void> clearImageLookups() => _prefs.remove(kImageCache);

  Future<void> clearAll() async {
    await clearImageLookups();
    await _prefs.remove(kInventory);
    await _prefs.remove(kReceipts);
    await _prefs.remove(kShopping);
    await _prefs.remove(kBarcodeNames);
    await _prefs.remove(kRecipeHistory);
  }
}
