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
  test('release ads require two distinct configured placements', () {
    const banner = 'ca-app-pub-1234567890123456/0123456789';
    const rewarded = 'ca-app-pub-1234567890123456/1234567890';
    expect(
      AdsConfig.releasePlacementsReady(banner: banner, rewarded: rewarded),
      isTrue,
    );
    for (final invalid in [
      '',
      'ca-app-pub-3940256099942544/9214589741',
      'ca-app-pub-1234567890123456~0123456789',
      'ca-app-pub-1234567890123456/123',
      'ca-app-pub-6543210987654321/0123456789',
      rewarded,
    ]) {
      expect(
        AdsConfig.releasePlacementsReady(banner: invalid, rewarded: rewarded),
        isFalse,
      );
      expect(
        AdsConfig.releasePlacementsReady(banner: rewarded, rewarded: invalid),
        isFalse,
      );
    }
  });

  test('disabled placements skip consent and ad initialization', () async {
    AdsConfig.enabled = false;
    platform.permission = true;
    await ads.init();
    expect(platform.starts, 0);
    expect(ads.canRequestAds, isFalse);
    expect(ads.privacyOptionsRequired, isFalse);
  });

  test('either sample placement keeps the profile warning visible', () {
    const banner = 'ca-app-pub-owner/banner';
    const rewarded = 'ca-app-pub-owner/rewarded';
    for (final id in [
      '',
      'ca-app-pub-3940256099942544/9214589741',
      'ca-app-pub-3940256099942544/2435281174',
    ]) {
      expect(
        AdsConfig.hasSamplePlacement(banner: id, rewarded: rewarded),
        isTrue,
      );
    }
    for (final id in [
      '',
      'ca-app-pub-3940256099942544/5224354917',
      'ca-app-pub-3940256099942544/1712485313',
    ]) {
      expect(
        AdsConfig.hasSamplePlacement(banner: banner, rewarded: id),
        isTrue,
      );
    }
    expect(
      AdsConfig.hasSamplePlacement(banner: banner, rewarded: rewarded),
      isFalse,
    );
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
