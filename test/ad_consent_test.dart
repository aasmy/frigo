import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/services/ads/ads_config.dart';
import 'package:pantry_ai/core/services/ads/ads_service.dart';

class _Platform extends Fake implements AdPlatform {
  bool? permission = false;
  bool updateFails = false;
  bool sdkFails = false;
  int starts = 0;
  final options = Completer<void>();

  @override
  Future<void> updateConsent() async {
    if (updateFails) throw StateError('offline');
  }

  @override
  Future<bool> allowed() async => permission ?? (throw StateError('unknown'));
  @override
  Future<bool> optionsRequired() async => true;
  @override
  Future<void> openOptions() => options.future;
  @override
  Future<void> initialize() async {
    starts++;
    if (sdkFails) throw StateError('unavailable');
  }
}

void main() {
  late _Platform platform;
  late AdsService ads;
  final enabled = AdsConfig.enabled;
  setUp(() {
    AdsConfig.enabled = true;
    platform = _Platform();
    ads = AdsService(platform);
  });
  tearDown(() {
    ads.dispose();
    AdsConfig.enabled = enabled;
  });
  test(
    'an error never grants permission or initializes ads on its own',
    () async {
      platform.updateFails = true;
      for (final state in [false, null]) {
        platform.permission = state;
        await ads.init();
        expect(ads.canRequestAds, isFalse);
        expect(ads.privacyOptionsRequired, isTrue);
      }
      expect(platform.starts, 0);
      platform.permission = true;
      await ads.init();
      expect(ads.canRequestAds, isTrue);
    },
  );
  test('privacy changes pause requests and invalidate cached ads', () async {
    platform.permission = true;
    await ads.init();
    final previous = ads.revision;
    final change = ads.showPrivacyOptions();
    expect(ads.canRequestAds, isFalse);
    expect(ads.revision, isNot(previous));
    platform.permission = false;
    platform.options.complete();
    await change;
    expect(ads.canRequestAds, isFalse);
    platform.permission = true;
    await ads.showPrivacyOptions();
    expect(ads.canRequestAds, isTrue);
    expect(platform.starts, 1);
  });
  test('disabled ads and failed SDK startup stay unavailable', () async {
    platform.permission = true;
    AdsConfig.enabled = false;
    await ads.init();
    expect(platform.starts, 0);
    AdsConfig.enabled = true;
    platform.sdkFails = true;
    await ads.init();
    expect(ads.canRequestAds, isFalse);
  });
}
