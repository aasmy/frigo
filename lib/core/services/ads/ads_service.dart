import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ads_config.dart';

class AdPlatform {
  const AdPlatform();

  Future<void> updateConsent() async {
    final done = Completer<bool>();
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () => done.complete(true),
      (_) => done.complete(false),
    );
    if (await done.future) {
      await ConsentForm.loadAndShowConsentFormIfRequired((_) {});
    }
  }

  Future<void> openOptions() => ConsentForm.showPrivacyOptionsForm((_) {});

  Future<bool> allowed() => ConsentInformation.instance.canRequestAds();

  Future<bool> optionsRequired() async =>
      await ConsentInformation.instance.getPrivacyOptionsRequirementStatus() ==
      PrivacyOptionsRequirementStatus.required;

  Future<void> initialize() async {
    await MobileAds.instance.initialize();
  }
}

/// The SDK decides whether the latest privacy choices allow requests.
class AdsService extends ChangeNotifier {
  AdsService(this._platform);
  static final AdsService instance = AdsService(const AdPlatform());
  final AdPlatform _platform;
  bool _initialized = false;
  bool _allowed = false;
  bool _checking = false;
  bool _optionsRequired = false;
  int _revision = 0;

  bool get canRequestAds => AdsConfig.enabled && _allowed && _initialized;
  bool get privacyOptionsRequired => _optionsRequired;
  int get revision => _revision;

  Future<void> init() => _refresh(_platform.updateConsent);

  Future<void> showPrivacyOptions() => _refresh(_platform.openOptions);

  Future<void> _refresh(Future<void> Function() prompt) async {
    if (!AdsConfig.enabled || _checking) return;
    _checking = true;
    _allowed = false;
    _revision++;
    notifyListeners();
    try {
      try {
        await prompt();
      } catch (_) {
        // An earlier choice may still be valid. Ask the SDK below.
      }
      try {
        _optionsRequired = await _platform.optionsRequired();
      } catch (_) {
        // Keep a previously visible privacy link available for retry.
      }
      if (!await _platform.allowed()) return;
      if (!_initialized) {
        await _platform.initialize();
        _initialized = true;
      }
      _allowed = true;
    } catch (_) {
      // No permission result or no SDK means no ad requests.
    } finally {
      _checking = false;
      notifyListeners();
    }
  }
}
