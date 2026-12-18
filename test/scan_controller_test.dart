import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pantry_ai/core/config/app_config.dart';
import 'package:pantry_ai/core/models/entitlements.dart';
import 'package:pantry_ai/core/providers/service_providers.dart';
import 'package:pantry_ai/core/repositories/entitlement_repository.dart';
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
  bool fail = false;

  @override
  Future<OcrResult> extractText({String? imagePath}) async {
    paths.add(imagePath);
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

  Future<void> setup({
    bool connected = true,
    int used = 0,
    ReceiptPicker? picker,
  }) async {
    SharedPreferences.setMockInitialValues({LocalStore.kSeeded: true});
    final store = LocalStore(await SharedPreferences.getInstance());
    await store.writeMap(
      LocalStore.kEntitlements,
      Entitlements(aiScansUsed: used, periodStart: DateTime.now()).toJson(),
    );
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
        return http.Response(
          r'{"text":"{\"items\":[{\"name\":\"Milk\"}]}"}',
          200,
        );
      }),
    );
    container = ProviderContainer(
      overrides: [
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

  test('a cancelled picker does not spend an allowance', () async {
    await setup(picker: (_) async => null);
    await scan.start(ScanSource.camera);
    expect(state(), isA<ScanIdle>());
    expect(used(), 0);
    expect(ocr.paths, isEmpty);
  });

  test('an unavailable camera never substitutes demo groceries', () async {
    await setup(picker: (_) async => throw StateError('unavailable'));
    await scan.start(ScanSource.camera);
    expect(state(), isA<ScanError>());
    expect(ocr.paths, isEmpty);
    expect(used(), 0);
    await expectLater(
      MockOcrService().extractText(imagePath: 'real.jpg'),
      throwsA(isA<OcrException>()),
    );
  });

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
      expect(hostedCalls, 0);
      expect(used(), AppConfig.freeAiScansPerMonth);
    },
  );

  test('on-device mode keeps working without any allowance', () async {
    await setup(connected: false, used: AppConfig.freeAiScansPerMonth);
    await scan.start(ScanSource.camera);
    expect((state() as ScanReview).hosted, isFalse);
    expect(used(), AppConfig.freeAiScansPerMonth);
  });

  test('retry after a local read error keeps the real image', () async {
    await setup();
    ocr.fail = true;
    await scan.start(ScanSource.gallery);
    expect(state(), isA<ScanError>());
    expect(used(), 0);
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

  test('closing the scanner ignores a late picker result', () async {
    final picked = Completer<String?>();
    await setup(picker: (_) => picked.future);
    final pending = scan.start(ScanSource.camera);
    scan.reset();
    picked.complete('late.jpg');
    await pending;
    expect(state(), isA<ScanIdle>());
    expect(ocr.paths, isEmpty);
    expect(used(), 0);
  });
}
