import 'package:flutter/foundation.dart';

/// Platform-specific placements default to sample units until configured.
/// See STORE_RELEASE.md for the app IDs and both unit IDs per platform.
class AdsConfig {
  const AdsConfig._();

  /// Master switch. Off for tests and anywhere the plugin has no platform
  /// implementation (web, desktop).
  static bool enabled =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  // Google's published test units — safe to run in debug forever.
  static const _testBannerAndroid = 'ca-app-pub-3940256099942544/9214589741';
  static const _testBannerIos = 'ca-app-pub-3940256099942544/2435281174';
  static const _testRewardedAndroid = 'ca-app-pub-3940256099942544/5224354917';
  static const _testRewardedIos = 'ca-app-pub-3940256099942544/1712485313';

  static const _bannerAndroid = String.fromEnvironment(
    'ADMOB_ANDROID_BANNER',
    defaultValue: '',
  );
  static const _bannerIos = String.fromEnvironment(
    'ADMOB_IOS_BANNER',
    defaultValue: '',
  );
  static const _rewardedAndroid = String.fromEnvironment(
    'ADMOB_ANDROID_REWARDED',
    defaultValue: '',
  );
  static const _rewardedIos = String.fromEnvironment(
    'ADMOB_IOS_REWARDED',
    defaultValue: '',
  );

  // defaultTargetPlatform rather than dart:io — this file is also compiled for
  // web, where dart:io does not exist.
  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static String get bannerUnitId {
    final configured = (_android ? _bannerAndroid : _bannerIos).trim();
    if (configured.isNotEmpty) return configured;
    return _android ? _testBannerAndroid : _testBannerIos;
  }

  static String get rewardedUnitId {
    final configured = (_android ? _rewardedAndroid : _rewardedIos).trim();
    if (configured.isNotEmpty) return configured;
    return _android ? _testRewardedAndroid : _testRewardedIos;
  }

  static bool get usingTestUnits =>
      hasSamplePlacement(banner: bannerUnitId, rewarded: rewardedUnitId);

  static bool hasSamplePlacement({
    required String banner,
    required String rewarded,
  }) {
    bool sample(String id) =>
        id.isEmpty || id.startsWith('ca-app-pub-3940256099942544/');
    return sample(banner) || sample(rewarded);
  }
}
