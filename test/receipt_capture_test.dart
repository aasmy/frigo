import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/config/app_config.dart';
import 'package:pantry_ai/features/scan/controller/receipt_picker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const picker = MethodChannel('plugins.flutter.io/image_picker');
  const kitchen = MethodChannel('com.frigo.app/kitchen');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    for (final source in [ScanSource.camera, ScanSource.gallery]) {
      test('$platform $source uses bounded receipt images', () async {
        final old = AppConfig.aiEnabled;
        addTearDown(() {
          messenger.setMockMethodCallHandler(picker, null);
          messenger.setMockMethodCallHandler(kitchen, null);
          debugDefaultTargetPlatformOverride = null;
          AppConfig.aiEnabled = old;
        });
        debugDefaultTargetPlatformOverride = platform;
        AppConfig.aiEnabled = false;
        final container = ProviderContainer(
          overrides: [receiptRecoveryProvider.overrideWithValue(null)],
        );
        addTearDown(container.dispose);
        messenger.setMockMethodCallHandler(kitchen, (_) async => true);
        MethodCall? call;
        messenger.setMockMethodCallHandler(picker, (request) async {
          call = request;
          return 'sample.jpg';
        });

        final read = await container.read(receiptPickerProvider)(source);
        expect(read, 'sample.jpg');
        expect(call?.method, 'pickImage');
        final args = call!.arguments as Map;
        expect(args['maxWidth'], 1600.0);
        expect(args['maxHeight'], args['maxWidth']);
        expect(args['imageQuality'], 72);
        expect(args['requestFullMetadata'], isFalse);
      });
    }
  }
}
