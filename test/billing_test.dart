import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:pantry_ai/core/config/app_config.dart';
import 'package:pantry_ai/core/services/billing/billing_service.dart';
import 'package:pantry_ai/core/services/frigo_api.dart';

class _Store extends Fake implements InAppPurchase {
  final updates = StreamController<List<PurchaseDetails>>.broadcast();
  final completed = <PurchaseDetails>[];
  final monthly = ProductDetails(
    id: AppConfig.proMonthlyId,
    title: 'Monthly',
    description: 'Pro',
    price: '3',
    rawPrice: 3,
    currencyCode: 'USD',
  );
  List<PurchaseDetails> owned = [];
  int attempts = 0;
  bool listed = true;

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => updates.stream;
  @override
  Future<bool> isAvailable() async => true;
  @override
  Future<ProductDetailsResponse> queryProductDetails(
    Set<String> identifiers,
  ) async => ProductDetailsResponse(
    productDetails: [if (listed) monthly],
    notFoundIDs: [],
  );
  @override
  Future<void> restorePurchases({String? applicationUserName}) async =>
      updates.add(owned);
  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async {
    attempts++;
    return true;
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async =>
      completed.add(purchase);
}

PurchaseDetails purchase({
  String product = AppConfig.proMonthlyId,
  PurchaseStatus status = PurchaseStatus.restored,
  String source = 'google_play',
}) => PurchaseDetails(
  productID: product,
  verificationData: PurchaseVerificationData(
    localVerificationData: 'private',
    serverVerificationData: 'proof',
    source: source,
  ),
  transactionDate: null,
  status: status,
)..pendingCompletePurchase = true;

void main() {
  late _Store store;
  late BillingService billing;
  late List<DateTime> grants;
  late List<http.Request> requests;
  late Future<http.Response> Function() respond;
  final expiry = DateTime.now()
      .toUtc()
      .add(const Duration(days: 2))
      .millisecondsSinceEpoch;
  http.Response active() =>
      http.Response(jsonEncode({'active': true, 'expiresAt': expiry}), 200);

  setUp(() {
    store = _Store();
    grants = [];
    requests = [];
    respond = () async => active();
    final api = FrigoApi(
      Uri.parse('https://example.org'),
      'install',
      MockClient((request) async {
        requests.add(request);
        return respond();
      }),
    );
    billing = BillingService(api, grants.add, store);
  });

  tearDown(() async {
    billing.dispose();
    await store.updates.close();
  });

  test(
    'quota screens only offer plans after the store returns a price',
    () async {
      expect(billing.hasPlans, isFalse);
      await billing.init();
      expect(billing.hasPlans, isTrue);
    },
  );
  test(
    'an empty catalog leaves the store available for restore only',
    () async {
      store.listed = false;
      await billing.init();
      expect(billing.available, isTrue);
      expect(billing.hasPlans, isFalse);
    },
  );

  test('startup restore checks the store proof before delivery', () async {
    final item = purchase();
    store.owned = [item];
    await billing.init();
    expect(requests.single.url.path, '/v1/subscription');
    expect(jsonDecode(requests.single.body), {
      'product': AppConfig.proMonthlyId,
      'proof': 'proof',
      'store': 'google_play',
    });
    expect(grants.single.millisecondsSinceEpoch, expiry);
    expect(store.completed, [item]);
    expect(billing.busy, isFalse);
  });

  test(
    'a new purchase waits for verification and ignores repeated taps',
    () async {
      await billing.init();
      final delayed = Completer<http.Response>();
      respond = () => delayed.future;
      await billing.buy(store.monthly);
      await billing.buy(store.monthly);
      expect(store.attempts, 1);
      store.updates.add([
        purchase(status: PurchaseStatus.purchased, source: 'app_store'),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(jsonDecode(requests.single.body)['store'], 'app_store');
      expect(billing.busy, isTrue);
      expect(grants, isEmpty);
      expect(store.completed, isEmpty);
      delayed.complete(active());
      await Future<void>.delayed(Duration.zero);
      expect(grants, hasLength(1));
      expect(store.completed, hasLength(1));
      expect(billing.busy, isFalse);
    },
  );

  test(
    'an outage keeps the purchase open for restore without a second charge',
    () async {
      store.owned = [purchase()];
      respond = () async => http.Response('private error', 503);
      await billing.init();
      expect(grants, isEmpty);
      expect(billing.message, BillingNotice.verifyFailed);
      expect(billing.needsRestore, isTrue);
      expect(billing.hasPlans, isFalse);
      expect(store.completed, isEmpty);
      await billing.buy(store.monthly);
      expect(store.attempts, 0);
      respond = () async => active();
      await billing.restore();
      expect(grants, hasLength(1));
      expect(store.completed, hasLength(1));
      expect(billing.needsRestore, isFalse);
    },
  );

  test(
    'unrelated, pending and missing store proofs never grant access',
    () async {
      store.owned = [
        purchase(product: 'other'),
        purchase(status: PurchaseStatus.pending),
        purchase(source: 'unsupported'),
      ];
      await billing.init();
      expect(requests, isEmpty);
      expect(grants, isEmpty);
      expect(store.completed, isEmpty);
    },
  );

  test('inactive, expired and malformed responses cannot unlock Pro', () async {
    await billing.init();
    for (final body in [
      '{"active":false,"expiresAt":null}',
      '{"active":true,"expiresAt":1}',
      '{"active":true}',
      'invalid',
    ]) {
      respond = () async => http.Response(body, 200);
      store.owned = [purchase()];
      await billing.restore();
    }
    expect(requests, hasLength(4));
    expect(grants, isEmpty);
    expect(store.completed, isEmpty);
  });

  test('without a server the store never opens', () async {
    final offline = BillingService(null, grants.add, store);
    addTearDown(offline.dispose);
    await offline.init();
    await offline.buy(store.monthly);
    expect(store.updates.hasListener, isFalse);
    expect(store.attempts, 0);
    expect(offline.available, isFalse);
  });
}
