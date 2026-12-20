import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/services/barcode_reader.dart';
import 'package:pantry_ai/core/services/camera_access.dart';
import 'package:pantry_ai/core/services/local_store.dart';
import 'package:pantry_ai/features/scan/controller/receipt_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.frigo.app/kitchen');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'receipt and barcode avoid capture when there is no connected camera',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = LocalStore(await SharedPreferences.getInstance());
      final recovery = ReceiptRecovery(store, () async => null);
      final container = ProviderContainer(
        overrides: [receiptRecoveryProvider.overrideWithValue(recovery)],
      );
      addTearDown(container.dispose);
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'hasCamera');
        calls++;
        return false;
      });
      final unavailable = throwsA(
        isA<PlatformException>().having(
          (e) => e.code,
          'code',
          'camera_unavailable',
        ),
      );
      await expectLater(
        container.read(receiptPickerProvider)(ScanSource.camera),
        unavailable,
      );
      expect(recovery.pending, isFalse);
      await expectLater(container.read(barcodeReaderProvider)!(), unavailable);
      expect(calls, 2);
    },
  );

  test('a reconnected camera is visible on the next attempt', () async {
    var connected = false;
    messenger.setMockMethodCallHandler(channel, (_) async => connected);
    await expectLater(requireCamera(), throwsA(isA<PlatformException>()));
    connected = true;
    await requireCamera();
  });
}
