import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// On Android an external capture app may start even with no cameras.
/// Query on every attempt so a newly attached device can be used.
Future<void> requireCamera() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  const channel = MethodChannel('com.frigo.app/kitchen');
  if (await channel.invokeMethod<bool>('hasCamera') != true) {
    throw PlatformException(code: 'camera_unavailable');
  }
}
