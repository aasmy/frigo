import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:pantry_ai/core/services/scan_metrics.dart';
import 'package:pantry_ai/core/services/receipt_photos.dart';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:pantry_ai/features/app/splash_screen.dart';
import 'package:pantry_ai/core/repositories/preferences_repository.dart';
import 'package:pantry_ai/features/scan/scan_screen.dart';
import 'package:pantry_ai/l10n/strings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pantry_ai/core/config/app_config.dart';
import 'package:pantry_ai/core/models/entitlements.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/inventory_item.dart';
import 'package:pantry_ai/core/providers/service_providers.dart';
import 'package:pantry_ai/core/repositories/entitlement_repository.dart';
import 'package:pantry_ai/core/repositories/inventory_repository.dart';
import 'package:pantry_ai/core/repositories/receipt_repository.dart';
import 'package:pantry_ai/core/models/receipt_item.dart';
import 'package:pantry_ai/core/services/ai/llm_client.dart';
import 'package:pantry_ai/core/services/ai/mock_ai_service.dart';
import 'package:pantry_ai/core/services/ai/proxy_client.dart';
import 'package:pantry_ai/core/services/frigo_api.dart';
import 'package:pantry_ai/core/services/local_store.dart';
import 'package:pantry_ai/core/services/ocr/mock_ocr_service.dart';
import 'package:pantry_ai/core/services/ocr/ocr_service.dart';
import 'package:pantry_ai/features/scan/controller/scan_controller.dart';

class _Ocr implements OcrService {
  final paths = <String?>[];
  String? printed;
  bool blurry = false;
  bool fail = false;
  bool requiresPhone = false;

  @override
  Future<OcrResult> extractText({String? imagePath}) async {
    paths.add(imagePath);
    if (printed != null) return OcrResult(rawText: printed!);
    if (blurry) return const OcrResult(rawText: '');
    if (requiresPhone && imagePath != null) {
      throw const OcrException('Unsupported', requiresPhone: true);
    }
    if (fail) throw const OcrException('Could not read the image.');
    return MockOcrService(latency: Duration.zero).extractText();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer container;
  late ScanController scan;
  late _Ocr ocr;
  late List<ScanSource> picks;
  late int hostedCalls;
  late bool unavailable;
  late List<ScanMetric> reports;

  Future<void> setup({
    bool connected = true,
    int used = 0,
    ReceiptPicker? picker,
    Future<String?> Function()? recover,
    ReceiptPhotos? photos,
    String? result,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final store = LocalStore(await SharedPreferences.getInstance());
    await store.writeMap(
      LocalStore.kEntitlements,
      Entitlements(aiScansUsed: used, periodStart: DateTime.now()).toJson(),
    );
    reports = [];
    ocr = _Ocr();
    picks = [];
    hostedCalls = 0;
    unavailable = false;
    final api = FrigoApi(
      Uri.parse('https://example.org'),
      store.installId,
      MockClient((request) async {
        hostedCalls++;
        if (unavailable) return http.Response('{}', 503);
        if (result != null) {
          return http.Response(jsonEncode({'text': result}), 200);
        }
        return http.Response(
          r'{"text":"{\"items\":[{\"name\":\"Milk\"}]}"}',
          200,
        );
      }),
    );
    container = ProviderContainer(
      overrides: [
        if (recover != null)
          receiptRecoveryProvider.overrideWithValue(
            ReceiptRecovery(store, recover),
          ),
        if (photos != null) receiptPhotosProvider.overrideWithValue(photos),
        scanReporterProvider.overrideWithValue(reports.add),
        localStoreProvider.overrideWithValue(store),
        llmClientProvider.overrideWithValue(
          connected ? ProxyClient(api, AiProvider.gemini) : null,
        ),
        localAiProvider.overrideWithValue(
          MockAiService(latency: Duration.zero),
        ),
        ocrServiceProvider.overrideWithValue(ocr),
        receiptPickerProvider.overrideWithValue((source) async {
          picks.add(source);
          return picker == null ? 'receipt.jpg' : await picker(source);
        }),
      ],
    );
    addTearDown(container.dispose);
    scan = container.read(scanControllerProvider.notifier);
  }

  int used() => container.read(entitlementProvider).aiScansUsed;
  ScanState state() => container.read(scanControllerProvider);

  test('only an interrupted receipt can recover a picker result', () async {
    var reads = 0;
    await setup(
      recover: () async {
        reads++;
        return 'recovered.jpg';
      },
    );
    final recovery = container.read(receiptRecoveryProvider)!;
    final store = container.read(localStoreProvider);
    expect(await recovery.take(), isNull);
    await store.setPendingReceipt('barcode');
    expect(await recovery.take(), isNull);
    await recovery.pick(ScanSource.camera, () async {
      expect(store.pendingReceipt, 'camera');
      return null;
    });
    expect(await recovery.take(), isNull);
    await expectLater(
      recovery.pick(ScanSource.gallery, () async => throw StateError('picker')),
      throwsStateError,
    );
    expect(await recovery.take(), isNull);
    expect(reads, 0);
    await store.setPendingReceipt('gallery');
    expect(await recovery.take(), (
      source: ScanSource.gallery,
      path: 'recovered.jpg',
    ));
    expect(await recovery.take(), isNull);
    expect(reads, 1);
  });

  test('failed recovery clears its marker and allows normal startup', () async {
    await setup(recover: () async => throw StateError('picker'));
    final store = container.read(localStoreProvider);
    await store.setPendingReceipt('camera');
    expect(await container.read(receiptRecoveryProvider)!.take(), isNull);
    expect(store.pendingReceipt, isNull);
  });

  testWidgets('launch resumes a receipt locally once with Home underneath', (
    tester,
  ) async {
    var attempts = 0;
    await setup(recover: () async => ++attempts == 1 ? null : 'returned.jpg');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    container.read(preferencesProvider.notifier).completeOnboarding();
    await container.read(localStoreProvider).setPendingReceipt('camera');
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SplashScreen()),
        GoRoute(path: '/home', builder: (_, _) => const Text('My home')),
        GoRoute(
          path: '/scan',
          builder: (_, route) =>
              ScanScreen(recovered: route.extra as RecoveredReceipt?),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(attempts, 0);
    expect(find.byType(SplashScreen), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(state(), isA<ScanReview>());
    expect(ocr.paths, ['returned.jpg']);
    expect(hostedCalls, 0);
    expect(used(), 0);
    expect(picks, isEmpty);
    expect(container.read(receiptsProvider), isEmpty);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('My home'), findsOneWidget);
    expect(reports.single.camera, isTrue);
  });

  Future<({ReceiptPhotos photos, File source, Directory root})>
  photoSetup() async {
    final root = await Directory.systemTemp.createTemp('receipt-test-');
    addTearDown(() => root.delete(recursive: true));
    final source = await File(
      '${root.path}/gallery.jpg',
    ).writeAsBytes([3, 9, 2]);
    final photos = ReceiptPhotos('${root.path}/history');
    await setup(
      connected: false,
      photos: photos,
      picker: (_) async => source.path,
    );
    return (photos: photos, source: source, root: root);
  }

  test('photo outlives the picker file and survives history undo', () async {
    final (:photos, :source, root: _) = await photoSetup();
    await scan.start(ScanSource.gallery);
    await scan.confirm();
    final history = container.read(receiptsProvider.notifier);
    final receipt = container.read(receiptsProvider).single;
    final saved = File(photos.resolve(receipt.imagePath)!);
    expect(saved.path, isNot(source.path));
    await source.delete();
    history.delete(receipt.id, allowUndo: true);
    history.save(receipt);
    await history.finishDelete(receipt);
    expect(await saved.readAsBytes(), [3, 9, 2]);
    history.delete(receipt.id, allowUndo: true);
    await history.finishDelete(receipt);
    expect(await saved.exists(), isFalse);
  });

  test('undo import, resave and clear leave the original untouched', () async {
    final (:photos, :source, root: _) = await photoSetup();
    await scan.start(ScanSource.camera);
    await scan.confirm();
    scan.undoImport();
    expect((state() as ScanReview).draft.imagePath, source.path);
    await scan.confirm();
    final saved = File(
      photos.resolve(container.read(receiptsProvider).single.imagePath)!,
    );
    expect(await saved.exists(), isTrue);
    await container.read(receiptsProvider.notifier).clear();
    expect(await saved.exists(), isFalse);
    expect(await source.readAsBytes(), [3, 9, 2]);
  });

  test('restart clears abandoned private copies only', () async {
    final (:photos, :source, :root) = await photoSetup();
    final keep = (await photos.keep(source.path))!;
    final orphan = await photos.keep(source.path);
    final next = ReceiptPhotos('${root.path}/history');
    next.reconcile({keep});
    final fresh = await next.keep(source.path);
    await next.remove(source.path);
    await next.remove('../gallery.jpg');
    expect(await File(next.resolve(keep)!).exists(), isTrue);
    expect(await File(next.resolve(orphan)!).exists(), isFalse);
    expect(await File(next.resolve(fresh)!).exists(), isTrue);
    expect(await source.exists(), isTrue);
    expect(await next.keep('missing.jpg'), 'missing.jpg');
  });

  test(
    'hosted names cannot drop plant sources or cooked rice storage',
    () async {
      await setup(
        result: jsonEncode({
          'items': [
            {
              'raw_name': 'OAT MLK',
              'name': 'Almond Milk',
              'category': 'Dairy',
              'storage': 'Pantry',
            },
            {
              'raw_name': 'COOKED RICE',
              'name': 'Rice',
              'category': 'Grains',
              'storage': 'Pantry',
            },
          ],
        }),
      );
      await scan.start(ScanSource.camera);
      final review = state() as ScanReview;
      expect(review.hosted, isTrue);
      final items = review.draft.items;
      expect(items.first.normalizedName.toLowerCase(), 'oat milk');
      expect(items.first.category, FoodCategory.drinks);
      expect(items.last.normalizedName, 'Cooked Rice');
      expect(
        items.every((row) => row.effectiveStorage == StorageLocation.fridge),
        isTrue,
      );
      await scan.confirm();
      expect(hostedCalls, 1);
      expect(used(), 1);
    },
  );

  test(
    'hosted measurements and prices cannot override the printed rows',
    () async {
      await setup(
        result: jsonEncode({
          'currency': 'EUR',
          'items': [
            {'name': 'Bananas', 'quantity': 3, 'unit': 'kg', 'price': 12},
            {'name': 'Baby Spinach', 'quantity': 90, 'unit': 'kg', 'price': 1},
            {'name': 'Baby Spinach', 'quantity': 7, 'unit': 'g', 'price': 3},
            {'name': 'Kale', 'quantity': 400, 'unit': 'g', 'price': 2},
          ],
        }),
      );
      ocr.printed =
          'GROCERY\nBABY SPINACH 200G 2.99\nBANANAS 1.75\nTOTAL USD 4.74';
      await scan.start(ScanSource.gallery);
      final review = state() as ScanReview;
      expect(review.hosted, isTrue);
      expect(review.draft.currency, 'USD');
      expect(review.draft.items.map((i) => i.quantityLabel), [
        'Amount unknown',
        '200 g',
        'Amount unknown',
        'Amount unknown',
      ]);
      expect(review.draft.items.map((i) => i.price), [1.75, 2.99, null, null]);
    },
  );

  test(
    'conflicting and ambiguous receipt matches cannot borrow amounts',
    () async {
      await setup(
        result: jsonEncode({
          'items': [
            {'name': 'Baby Spinach', 'quantity': 700, 'unit': 'g'},
            {'name': 'Brown Rice', 'raw_name': 'BABY SPINACH 200G'},
          ],
        }),
      );
      ocr.printed =
          'GROCERY\nBABY SPINACH 200G 2.99\nBABY SPINACH 100G 1.49\nBROWN RICE 1KG 4.50';
      await scan.start(ScanSource.gallery);
      final rows = (state() as ScanReview).draft.items;
      expect(rows, hasLength(2));
      expect(rows.every((i) => !i.quantityKnown && i.price == null), isTrue);
    },
  );

  test(
    'a fabricated numeric product name returns to the local receipt',
    () async {
      await setup(
        result: jsonEncode({
          'items': [
            {'name': 'Bananas 13kg'},
          ],
        }),
      );
      ocr.printed = 'GROCERY\nBANANAS 1.75\nBROWN RICE 1KG 4.50';
      await scan.start(ScanSource.gallery);
      final review = state() as ScanReview;
      expect(review.hosted, isFalse);
      expect(review.draft.items.first.quantityKnown, isFalse);
      expect(used(), 0);
    },
  );

  test('explicit tuna labels survive a contradictory hosted result', () async {
    await setup(
      result: jsonEncode({
        'items': [
          {
            'raw_name': 'FRESH TUNA',
            'name': 'Canned Tuna',
            'storage': 'Pantry',
          },
          {'raw_name': 'CANNED TUNA', 'name': 'Tuna', 'storage': 'Fridge'},
        ],
      }),
    );
    await scan.start(ScanSource.gallery);
    final items = (state() as ScanReview).draft.items;
    expect(items.first.effectiveStorage, StorageLocation.fridge);
    expect(items.first.normalizedName.toLowerCase(), 'fresh tuna');
    expect(items.last.effectiveStorage, StorageLocation.pantry);
    expect(items.last.normalizedName.toLowerCase(), 'canned tuna');
  });

  test('receipt edits do not assign cold dates to pantry meat', () async {
    await setup();
    await scan.start(ScanSource.demo);
    final rows = (state() as ScanReview).draft.items;
    final row = rows.firstWhere((i) => i.normalizedName == 'Chicken Breast');
    scan.updateItem(row.copyWith(storageLocation: StorageLocation.pantry));
    await scan.confirm();
    final saved = container
        .read(inventoryProvider)
        .firstWhere((i) => i.displayName == row.normalizedName);
    expect(saved.storageLocation, StorageLocation.pantry);
    expect(saved.trackedDate, isNull);
    expect(saved.status, FreshnessStatus.unknown);
  });

  test(
    'bulk selection preserves corrections and ignores non-food rows',
    () async {
      await setup();
      await scan.start(ScanSource.demo);
      List<ReceiptItem> rows() => (state() as ScanReview).draft.items;
      final date = DateTime(2027, 1, 3);
      scan.updateItem(rows().first.copyWith(packageDate: date, quantity: 3));
      scan.updateItem(rows()[1].copyWith(isFood: false, included: false));
      final skipped = rows()[1];
      scan.selectGroceries(false);
      expect(rows().where((i) => i.isFood && i.included), isEmpty);
      expect((state() as ScanReview).edited, isTrue);
      await scan.confirm();
      expect(container.read(inventoryProvider), isEmpty);
      scan.updateItem(rows().first.copyWith(included: true));
      scan.selectGroceries(true);
      expect(rows()[1], same(skipped));
      expect(rows().where((i) => i.isFood).every((i) => i.included), isTrue);
      expect(rows().first.packageDate, date);
      expect(rows().first.quantity, 3);
      final total = rows().where((i) => i.isFood).length;
      await scan.confirm();
      scan.selectGroceries(false);
      expect((state() as ScanComplete).addedCount, total);
      expect(used(), 0);
    },
  );

  test('clearing the selection can import a single grocery', () async {
    await setup();
    await scan.start(ScanSource.demo);
    scan.selectGroceries(false);
    final item = (state() as ScanReview).draft.items.lastWhere((i) => i.isFood);
    scan.updateItem(item.copyWith(included: true));
    await scan.confirm();
    expect(
      container.read(inventoryProvider).single.displayName,
      item.normalizedName,
    );
    scan.undoImport();
    final restored = (state() as ScanReview).draft.items;
    expect(restored.where((i) => i.isFood && i.included).single.id, item.id);
  });

  testWidgets('review counts match the action from the first frame', (
    tester,
  ) async {
    await setup(connected: false);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ScanScreen(),
        ),
      ),
    );
    final read = scan.start(ScanSource.demo);
    await tester.pump(const Duration(milliseconds: 10));
    await read;
    final draft = (state() as ScanReview).draft;
    final count = draft.items.where((row) => row.isFood).length;
    expect(count, greaterThan(1));
    await tester.pump();
    void check(int selected, String action) {
      expect(find.text('$selected of $count selected'), findsOneWidget);
      expect(find.text(action), findsOneWidget);
    }

    check(count, 'Add $count items to kitchen');
    await tester.tap(find.text('Deselect all'));
    await tester.pump();
    check(0, 'Select groceries');
    await tester.tap(find.text('Select all'));
    await tester.pump();
    check(count, 'Add $count items to kitchen');
  });

  testWidgets('back keeps corrections until the review is discarded', (
    tester,
  ) async {
    await setup();
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SizedBox()),
        GoRoute(path: '/scan', builder: (_, _) => const ScanScreen()),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    router.push('/scan');
    await tester.pumpAndSettle();
    final read = scan.start(ScanSource.demo);
    await tester.pump(const Duration(milliseconds: 10));
    await read;
    expect((state() as ScanReview).needsDiscardCheck, isFalse);
    scan.setMerchant('Corner shop');
    final changed = state();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep reviewing'));
    await tester.pumpAndSettle();
    expect(state(), same(changed));
    expect(router.canPop(), isTrue);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(state(), isA<ScanIdle>());
    expect(router.canPop(), isFalse);
    expect(container.read(receiptsProvider), isEmpty);
  });

  test('protect even an unedited hosted read from accidental close', () async {
    await setup();
    await scan.start(ScanSource.gallery);
    final review = state() as ScanReview;
    expect(review.edited, isFalse);
    expect(review.needsDiscardCheck, isTrue);
    expect(used(), 1);
  });

  test(
    'explicit coconut milk cans keep their label across a hosted import',
    () async {
      await setup(
        result: jsonEncode({
          'items': [
            {
              'raw_name': 'CANNED COCONUT MILK',
              'name': 'Coconut Milk',
              'category': 'Dairy',
            },
            {'raw_name': 'COCONUT MLK', 'name': 'Milk', 'storage': 'Pantry'},
          ],
        }),
      );
      await scan.start(ScanSource.camera);
      await scan.confirm();
      final saved = container.read(inventoryProvider);
      expect(saved.first.category, FoodCategory.pantry);
      expect(saved.first.unit, 'can');
      expect(saved.first.trackedDate, isNull);
      expect(saved.last.category, FoodCategory.drinks);
      expect(saved.last.storageLocation, StorageLocation.fridge);
    },
  );

  test(
    'a hosted read cannot discard printed can and refrigeration cues',
    () async {
      await setup(
        result: jsonEncode({
          'items': [
            {'raw_name': 'CANNED SALMON KEEP REFRIGERATED', 'name': 'Salmon'},
            {'raw_name': 'CANNED CHICKEN', 'name': 'Chicken'},
            {'raw_name': 'FRESH SALMON', 'name': 'Canned Salmon'},
          ],
        }),
      );
      await scan.start(ScanSource.camera);
      final printed = DateTime(2027, 3, 1);
      final first = (state() as ScanReview).draft.items.first;
      scan.updateItem(first.copyWith(packageDate: printed));
      await scan.confirm();
      final saved = container.read(inventoryProvider);
      expect(saved, hasLength(3));
      for (final item in saved.take(2)) {
        expect(item.category, FoodCategory.pantry);
        expect(item.unit, 'can');
        expect(item.estimatedExpirationDate, isNull);
      }
      expect(saved.first.trackedDate, printed);
      expect(saved[1].trackedDate, isNull);
      expect(saved.first.storageLocation, StorageLocation.fridge);
      expect(saved[1].storageLocation, StorageLocation.pantry);
      expect(saved.last.storageLocation, StorageLocation.fridge);
      expect(saved.last.category, FoodCategory.meat);
      expect(saved.last.trackedDate, isNotNull);
    },
  );

  test('a cancelled picker does not spend an allowance', () async {
    await setup(picker: (_) async => null);
    await scan.start(ScanSource.camera);
    expect(state(), isA<ScanIdle>());
    expect(reports.single.outcome, ScanOutcome.cancelled);
    expect(used(), 0);
    expect(ocr.paths, isEmpty);
  });

  test('an unavailable camera never substitutes demo groceries', () async {
    await setup(picker: (_) async => throw StateError('unavailable'));
    await scan.start(ScanSource.camera);
    expect(state(), isA<ScanError>());
    expect((state() as ScanError).issue, ScanIssue.camera);
    expect(reports.single.outcome, ScanOutcome.pickerError);
    expect(ocr.paths, isEmpty);
    expect(used(), 0);
    await expectLater(
      MockOcrService().extractText(imagePath: 'real.jpg'),
      throwsA(isA<OcrException>()),
    );
  });

  test(
    'phone-only errors offer a separate local sample instead of retrying',
    () async {
      await setup();
      ocr.requiresPhone = true;
      await scan.start(ScanSource.gallery);
      final error = state() as ScanError;
      expect(error.issue, ScanIssue.phoneOnly);
      expect(error.canRetry, isFalse);
      await scan.start(ScanSource.demo);
      expect((state() as ScanReview).hosted, isFalse);
      expect(picks, [ScanSource.gallery]);
      expect(used(), 0);
      expect(hostedCalls, 0);
    },
  );

  test('a sample is local even with an exhausted connected plan', () async {
    await setup(used: AppConfig.freeAiScansPerMonth);
    await scan.start(ScanSource.demo);
    expect((state() as ScanReview).hosted, isFalse);
    expect(picks, isEmpty);
    expect(hostedCalls, 0);
    expect(used(), AppConfig.freeAiScansPerMonth);
  });

  test(
    'quota gates the picker but still allows a local read from the same source',
    () async {
      await setup(used: AppConfig.freeAiScansPerMonth);
      await scan.start(ScanSource.gallery);
      expect(state(), isA<ScanQuotaExhausted>());
      expect(picks, isEmpty);
      await scan.readLocally();
      expect(picks, [ScanSource.gallery]);
      expect((state() as ScanReview).fellBack, isFalse);
      scan.reset();
      expect(reports.map((e) => e.outcome), [
        ScanOutcome.quota,
        ScanOutcome.discarded,
      ]);
      expect(reports.last.reader, ScanReader.local);
      expect(hostedCalls, 0);
      expect(used(), AppConfig.freeAiScansPerMonth);
    },
  );

  test(
    'a new month releases a blocked scan without opening the camera',
    () async {
      await setup(used: AppConfig.freeAiScansPerMonth);
      await scan.start(ScanSource.camera);
      final account = container.read(entitlementProvider.notifier);
      final now = DateTime.now();
      account.refreshPeriod(now);
      expect(state(), isA<ScanQuotaExhausted>());
      final next = DateTime(now.year, now.month + 1);
      account.refreshPeriod(next);
      expect(state(), isA<ScanIdle>());
      expect(picks, isEmpty);
      expect(used(), 0);
      final stored = container
          .read(localStoreProvider)
          .readMap(LocalStore.kEntitlements)!;
      expect(Entitlements.fromJson(stored).periodStart, next);
      await scan.start(ScanSource.gallery);
      expect(picks, [ScanSource.gallery]);
      expect(used(), 1);
      account.refreshPeriod(DateTime(now.year, now.month + 2));
      expect(state(), isA<ScanReview>());
    },
  );

  test('on-device mode keeps working without any allowance', () async {
    await setup(connected: false, used: AppConfig.freeAiScansPerMonth);
    await scan.start(ScanSource.camera);
    expect((state() as ScanReview).hosted, isFalse);
    expect(used(), AppConfig.freeAiScansPerMonth);
  });

  for (final source in [ScanSource.camera, ScanSource.gallery]) {
    test(
      'unreadable receipt reopens $source and uses only the new image',
      () async {
        var attempts = 0;
        await setup(
          connected: false,
          picker: (_) async => 'photo${++attempts}.jpg',
        );
        ocr.blurry = true;
        await scan.start(source);
        expect((state() as ScanError).newPhoto, source);
        ocr.blurry = false;
        await Future.wait([scan.retry(), scan.retry()]);
        expect(picks, [source, source]);
        expect(ocr.paths, ['photo1.jpg', 'photo2.jpg']);
        expect((state() as ScanReview).hosted, isFalse);
        expect(used(), 0);
        expect(hostedCalls, 0);
      },
    );
  }

  test('a cancelled retake does not reread the rejected photo', () async {
    await setup(picker: (_) async => null);
    ocr.blurry = true;
    await scan.resumePick((source: ScanSource.camera, path: 'old.jpg'));
    await scan.retry();
    expect(state(), isA<ScanIdle>());
    expect(picks, [ScanSource.camera]);
    expect(ocr.paths, ['old.jpg']);
    expect(used(), 0);
    expect(hostedCalls, 0);
  });

  test('retry after a local read error keeps the real image', () async {
    await setup();
    ocr.fail = true;
    await scan.start(ScanSource.gallery);
    expect(state(), isA<ScanError>());
    expect(used(), 0);
    expect((state() as ScanError).issue, ScanIssue.photo);
    ocr.fail = false;
    await scan.retry();
    expect((state() as ScanReview).hosted, isTrue);
    expect(ocr.paths, ['receipt.jpg', 'receipt.jpg']);
    expect(picks, [ScanSource.gallery]);
    expect(used(), 1);
  });

  test(
    'hosted failure falls back free, then a successful retry counts once',
    () async {
      await setup();
      unavailable = true;
      await scan.start(ScanSource.gallery);
      expect((state() as ScanReview).fellBack, isTrue);
      expect(used(), 0);
      unavailable = false;
      await Future.wait([scan.retry(), scan.retry()]);
      expect((state() as ScanReview).fellBack, isFalse);
      expect(hostedCalls, 2);
      expect(picks, hasLength(1));
      expect(used(), 1);
    },
  );

  test(
    'confirming a hosted read once adds the food without another request',
    () async {
      await setup();
      await scan.start(ScanSource.camera);
      expect(hostedCalls, 1);
      final row = (state() as ScanReview).draft.items.single;
      expect(
        row.copyWith(unit: 'piece', quantity: 3).quantityLabel,
        '3 pieces',
      );
      scan.updateItem(row.copyWith(included: false));
      await scan.confirm();
      expect(state(), isA<ScanReview>());
      expect(container.read(receiptsProvider), isEmpty);
      scan.updateItem(row.copyWith(quantity: .25));
      await Future.wait([scan.confirm(), scan.confirm()]);
      expect(container.read(inventoryProvider).single.quantity, .25);
      expect(
        container.read(receiptsProvider).single.items.single.quantity,
        .25,
      );
      expect(hostedCalls, 1);
      expect(used(), 1);
    },
  );

  test(
    'unmeasured batches stay unknown until the shopper sets an amount',
    () async {
      await setup(connected: false);
      await scan.start(ScanSource.demo);
      await scan.confirm();
      final lot = container
          .read(inventoryProvider)
          .firstWhere((i) => i.displayName == 'Bananas');
      expect(lot.quantityLabel, 'Amount unknown');
      final saved = InventoryItem.fromJson(lot.toJson());
      expect(saved.quantityKnown, isFalse);
      final kitchen = container.read(inventoryProvider.notifier);
      kitchen.applyConsumption([
        ConsumptionChange(
          itemId: lot.id,
          action: ConsumptionAction.usedSome,
          remainingQuantity: 0.5,
        ),
      ]);
      expect(kitchen.byId(lot.id)!.quantityKnown, isFalse);
      expect(kitchen.byId(lot.id)!.quantity, lot.quantity);
      final correction = saved.copyWith(quantity: 250, unit: 'g');
      kitchen.updateItem(correction);
      expect(kitchen.byId(lot.id)!.quantityLabel, '250 g');
    },
  );

  test(
    'a sample starts today and only selected groceries reach the kitchen',
    () async {
      await setup();
      await scan.start(ScanSource.demo);
      final receipt = (state() as ScanReview).draft;
      final now = DateTime.now();
      expect(receipt.purchaseDate, DateTime(now.year, now.month, now.day));
      final row = receipt.items.firstWhere((r) => r.isFood);
      scan.updateItem(row.copyWith(included: false));
      await scan.confirm();
      final saved = container
          .read(receiptsProvider)
          .single
          .items
          .firstWhere((r) => r.id == row.id);
      expect(ReceiptItem.fromJson(saved.toJson()).included, isFalse);
      expect(
        ReceiptItem.fromJson(saved.toJson()..remove('included')).included,
        isTrue,
      );
      final items = container.read(inventoryProvider);
      expect(reports, isEmpty);
      expect(items.length, receipt.foodItemCount - 1);
      expect(
        items.every(
          (i) => i.receiptId == receipt.id && i.daysUntilExpiration! >= 0,
        ),
        isTrue,
      );
      expect(hostedCalls, 0);
    },
  );

  test(
    'an edited fallback keeps corrections and does not spend a retry',
    () async {
      await setup();
      unavailable = true;
      await scan.start(ScanSource.camera);
      final today = DateTime.now();
      final day = DateTime(today.year, today.month, today.day - 2);
      scan.setPurchaseDate(day);
      scan.setPurchaseDate(today.add(const Duration(days: 2)));
      scan.setMerchant('Market');
      unavailable = false;
      await scan.retry();
      final review = state() as ScanReview;
      expect(review.edited, isTrue);
      expect(review.draft.merchant, 'Market');
      expect(review.draft.purchaseDate, day);
      expect(hostedCalls, 1);
      await scan.confirm();
      expect(
        container.read(inventoryProvider).every((i) => i.purchaseDate == day),
        isTrue,
      );
      expect(used(), 0);
    },
  );

  test(
    'a reviewed package date stays separate from the purchase and estimate',
    () async {
      await setup();
      await scan.start(ScanSource.demo);
      final row = (state() as ScanReview).draft.items.firstWhere(
        (i) => i.isFood,
      );
      final printed = DateTime(2027, 5, 12);
      final edited = row.copyWith(packageDate: printed);
      expect(ReceiptItem.fromJson(edited.toJson()).packageDate, printed);
      expect(edited.copyWith(packageDate: null).packageDate, isNull);
      scan.updateItem(edited.copyWith(quantity: 3));
      scan.setPurchaseDate(DateTime(2026, 1, 1));
      await scan.confirm();
      final receipt = container.read(receiptsProvider).single;
      expect(
        receipt.items.singleWhere((i) => i.id == row.id).packageDate,
        printed,
      );
      final stock = container.read(inventoryProvider);
      final food = stock.singleWhere((i) => i.packageDate != null);
      expect(food.trackedDate, printed);
      expect(food.purchaseDate, DateTime(2026, 1, 1));
      expect(food.estimatedExpirationDate, isNotNull);
      expect(food.quantity, 3);
      expect(used(), 0);
    },
  );

  test(
    'a missed item stays in the draft until confirm and shares its receipt date',
    () async {
      await setup();
      await scan.start(ScanSource.gallery);
      final first = (state() as ScanReview).draft;
      final item = ReceiptItem(
        id: 'missed',
        rawName: 'Tomates',
        normalizedName: 'Tomates',
        category: FoodCategory.produce,
        quantity: 2,
        unit: 'piece',
        isFood: true,
        confidence: 1,
        packageDate: DateTime(2027, 1, 4),
      );
      scan.addItem(item);
      scan.addItem(item);
      expect(
        (state() as ScanReview).draft.items.length,
        first.items.length + 1,
      );
      expect((state() as ScanReview).edited, isTrue);
      expect(container.read(inventoryProvider), isEmpty);
      expect(container.read(receiptsProvider), isEmpty);
      await scan.retry();
      expect(hostedCalls, 1);
      scan.setPurchaseDate(DateTime(2026, 1, 1));
      scan.updateItem(item.copyWith(quantity: 3));
      await scan.confirm();
      final saved = container.read(receiptsProvider).single;
      expect(saved.id, first.id);
      expect(saved.items.last.quantity, 3);
      expect(saved.total, first.total);
      final food = container
          .read(inventoryProvider)
          .singleWhere((i) => i.displayName == 'Tomates');
      expect(food.receiptId, saved.id);
      expect(food.packageDate, item.packageDate);
      expect(food.purchaseDate, DateTime(2026, 1, 1));
      expect(food.quantity, 3);
      expect(used(), 1);
    },
  );

  test(
    'undo keeps an earlier identical import and reuses the paid review',
    () async {
      await setup();
      await scan.start(ScanSource.gallery);
      await scan.confirm();
      final first = container.read(inventoryProvider).single;
      final receipt = container.read(receiptsProvider).single;
      scan.reset();
      reports.clear();

      await scan.start(ScanSource.gallery);
      scan.setMerchant('Market');
      final review = state() as ScanReview;
      await scan.confirm();
      expect(container.read(inventoryProvider), hasLength(2));
      scan.undoImport();
      scan.undoImport();
      expect(state(), same(review));
      expect(container.read(inventoryProvider).single, same(first));
      expect(container.read(receiptsProvider).single, same(receipt));
      expect(reports, isEmpty);
      scan.updateItem(review.draft.items.single.copyWith(quantity: 2));
      await scan.confirm();
      expect(container.read(inventoryProvider).first.quantity, 2);
      expect(container.read(receiptsProvider), hasLength(2));
      expect(hostedCalls, 2);
      expect(picks, hasLength(2));
      expect(used(), 2);
      scan.reset();
      expect(reports.single.outcome, ScanOutcome.saved);
      expect(reports.single.edited, isTrue);
      scan.undoImport();
      expect(container.read(inventoryProvider), hasLength(2));
    },
  );

  test(
    'undoing a sample and closing leaves no demo history or groceries',
    () async {
      await setup();
      await scan.start(ScanSource.demo);
      await scan.confirm();
      expect(container.read(inventoryProvider), isNotEmpty);
      scan.undoImport();
      scan.reset();
      expect(container.read(inventoryProvider), isEmpty);
      expect(container.read(receiptsProvider), isEmpty);
      expect(reports, isEmpty);
      expect(used(), 0);
    },
  );

  test('closing the scanner ignores a late picker result', () async {
    final picked = Completer<String?>();
    await setup(picker: (_) => picked.future);
    final pending = scan.start(ScanSource.camera);
    scan.reset();
    picked.complete('late.jpg');
    await pending;
    expect(reports.single.outcome, ScanOutcome.interrupted);
    expect(state(), isA<ScanIdle>());
    expect(ocr.paths, isEmpty);
    expect(used(), 0);
  });
  test('each completed review has one summary even after closing', () async {
    await setup();
    unavailable = true;
    await scan.start(ScanSource.gallery);
    expect(reports, isEmpty);
    unavailable = false;
    await scan.retry();
    scan.setMerchant('Private');
    await scan.confirm();
    scan.reset();
    expect(reports, [
      (
        camera: false,
        outcome: ScanOutcome.retried,
        reader: ScanReader.fallback,
        edited: false,
      ),
      (
        camera: false,
        outcome: ScanOutcome.saved,
        reader: ScanReader.hosted,
        edited: true,
      ),
    ]);
  });

  test('failed reads are separate from the next attempt', () async {
    await setup();
    ocr.fail = true;
    await scan.start(ScanSource.camera);
    ocr.fail = false;
    await scan.retry();
    scan.reset();
    scan.reset();
    expect(reports.map((r) => r.outcome), [
      ScanOutcome.readError,
      ScanOutcome.discarded,
    ]);
    expect(reports.first.camera, isTrue);
  });

  test(
    'metrics send only the six fixed fields and never retry offline',
    () async {
      final requests = <http.Request>[];
      final api = FrigoApi(
        Uri.parse('https://example.org'),
        'session',
        MockClient((request) async {
          requests.add(request);
          throw http.ClientException('offline');
        }),
      );
      await sendScanMetric(
        api,
        (
          camera: true,
          outcome: ScanOutcome.saved,
          reader: ScanReader.local,
          edited: false,
        ),
        9,
        'android',
      );
      expect(requests.single.url.path, '/v1/scan-metrics');
      expect(jsonDecode(requests.single.body), {
        'build': 9,
        'platform': 'android',
        'source': 'camera',
        'outcome': 'saved',
        'reader': 'local',
        'edited': false,
      });
    },
  );
}
