import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_storekit/store_kit_wrappers.dart';

import '../../config/app_config.dart';
import '../frigo_api.dart';

enum BillingNotice {
  oldIos,
  storeDisconnected,
  storeUnavailable,
  pricesFailed,
  startFailed,
  noSubscription,
  restoreFailed,
  pendingApproval,
  purchaseFailed,
  expiredPlan,
  activePlan,
  verifyFailed,
  finishFailed,
}

/// Purchases and restores share a single, ordered verification queue.
class BillingService extends ChangeNotifier {
  BillingService(this._api, this._grant, [this._store])
    : _starting = _api != null;

  final FrigoApi? _api;
  final void Function(DateTime until) _grant;
  final InAppPurchase? _store;
  late final InAppPurchase _iap = _store ?? InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _sub;
  Future<void> _queue = Future.value();
  bool _disposed = false;
  bool _starting;
  bool _available = false;
  bool _buying = false;
  bool _needsRestore = false;
  bool _restoring = false;
  int _checking = 0;
  BillingNotice? _message;
  List<ProductDetails> _products = const [];

  // Store availability may be transient. Keep the restore path when configured.
  bool get configured => _api != null;
  bool get starting => _starting;
  bool get available => _available;
  bool get needsRestore => _needsRestore;
  bool get busy => _starting || _buying || _restoring || _checking > 0;
  BillingNotice? get message => _message;
  List<ProductDetails> get products => _products;

  ProductDetails? get monthly => _byId(AppConfig.proMonthlyId);
  ProductDetails? get yearly => _byId(AppConfig.proYearlyId);

  bool get hasPlans =>
      available &&
      !starting &&
      !needsRestore &&
      (monthly != null || yearly != null);

  ProductDetails? _byId(String id) {
    for (final p in _products) {
      if (p.id == id) return p;
    }
    return null;
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> init() async {
    if (_api == null || _sub != null || _disposed) return;
    try {
      // Older Apple stores return a legacy receipt instead of a JWS.
      if (defaultTargetPlatform == TargetPlatform.iOS &&
          !await SKRequestMaker.supportsStoreKit2()) {
        _message = BillingNotice.oldIos;
        return;
      }
      if (_disposed) return;
      _sub = _iap.purchaseStream.listen(
        _enqueue,
        onError: (Object _) {
          _buying = false;
          _message = BillingNotice.storeDisconnected;
          _changed();
        },
      );
      _available = await _iap.isAvailable();
      if (!_available || _disposed) return;

      // Play queries owned products and StoreKit 2 reads current entitlements.
      await Future.wait([restore(silent: true), _loadProducts()]);
    } catch (_) {
      _message = BillingNotice.storeUnavailable;
    } finally {
      _starting = false;
      _changed();
    }
  }

  Future<void> _loadProducts() async {
    final response = await _iap.queryProductDetails(AppConfig.proProductIds);
    _products = response.productDetails
        .where((p) => AppConfig.proProductIds.contains(p.id))
        .toList();
    if (response.error != null) {
      _message ??= BillingNotice.pricesFailed;
    }
  }

  Future<void> buy(ProductDetails product) async {
    if (busy || _needsRestore || !_available || !_products.contains(product)) {
      return;
    }
    _buying = true;
    _message = null;
    _changed();
    try {
      if (await _iap.buyNonConsumable(
        purchaseParam: PurchaseParam(productDetails: product),
      )) {
        return; // The purchase stream delivers the result.
      }
    } catch (_) {
      // Store errors can contain purchase data. Keep them out of logs and UI.
    }
    _buying = false;
    _message = BillingNotice.startFailed;
    _changed();
  }

  Future<void> restore({bool silent = false}) async {
    if (!_available || _restoring || _buying || _checking > 0) return;
    _restoring = true;
    _message = null;
    _changed();
    try {
      await _iap.restorePurchases();
      // The native call may complete before the stream delivers its batch.
      await Future<void>.delayed(Duration.zero);
      await _queue;
      if (!silent && _message == null) _needsRestore = false;
      if (!silent) _message ??= BillingNotice.noSubscription;
    } catch (_) {
      _message = BillingNotice.restoreFailed;
    } finally {
      _restoring = false;
      _changed();
    }
  }

  void _enqueue(List<PurchaseDetails> purchases) {
    if (purchases.isEmpty) return;
    _checking++;
    _changed();
    _queue = _queue.then((_) async {
      try {
        for (final purchase in purchases) {
          if (_disposed) return;
          await _process(purchase);
        }
      } finally {
        _checking--;
        _changed();
      }
    });
  }

  Future<void> _process(PurchaseDetails purchase) async {
    if (!AppConfig.proProductIds.contains(purchase.productID)) return;
    _buying = false;
    switch (purchase.status) {
      case PurchaseStatus.pending:
        _message = BillingNotice.pendingApproval;
        return;
      case PurchaseStatus.error:
        _message = BillingNotice.purchaseFailed;
      case PurchaseStatus.canceled:
        _message = null;
      case PurchaseStatus.purchased:
      case PurchaseStatus.restored:
        try {
          final data = purchase.verificationData;
          if (!const {'app_store', 'google_play'}.contains(data.source) ||
              data.serverVerificationData.trim().isEmpty) {
            throw const FormatException();
          }
          final result = await _api!.post('/v1/subscription', {
            'store': data.source,
            'proof': data.serverVerificationData,
            'product': purchase.productID,
          }, timeout: const Duration(seconds: 22));
          if (_disposed) return;
          if (result['active'] == false && result['expiresAt'] == null) {
            _needsRestore = false;
            _message = BillingNotice.expiredPlan;
            return;
          }
          final expiry = result['expiresAt'];
          if (result['active'] != true || expiry is! int) {
            throw const FormatException();
          }
          final until = DateTime.fromMillisecondsSinceEpoch(
            expiry,
            isUtc: true,
          );
          if (!until.isAfter(DateTime.now())) throw const FormatException();
          _needsRestore = false;
          _grant(until);
          _message = BillingNotice.activePlan;
        } catch (_) {
          _needsRestore = true;
          // Leave undelivered transactions open for a retry.
          _message = BillingNotice.verifyFailed;
          return;
        }
    }

    if (purchase.pendingCompletePurchase) {
      try {
        await _iap.completePurchase(purchase);
      } catch (_) {
        _message = BillingNotice.finishFailed;
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _sub?.cancel();
    super.dispose();
  }
}
