import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../models/entitlements.dart';
import '../providers/service_providers.dart';
import '../services/ads/rewarded_ad_service.dart';
import '../services/billing/billing_service.dart';
import '../services/local_store.dart';

/// Single source of truth for tier and free-allowance state.
///
/// Check periods on load and on calendar changes. Check again when charging
/// for a request in case it finished after midnight.
class EntitlementNotifier extends Notifier<Entitlements> {
  late final LocalStore _store;
  Timer? _expiry;

  @override
  Entitlements build() {
    _store = ref.watch(localStoreProvider);
    final json = _store.readMap(LocalStore.kEntitlements);
    final loaded = json == null
        ? const Entitlements()
        : Entitlements.fromJson(json);

    ref.onDispose(() => _expiry?.cancel());
    final rolled = loaded.rolled();
    if (rolled != loaded || json?.containsKey('is_pro') == true) {
      _store.writeMap(LocalStore.kEntitlements, rolled.toJson());
    }
    return rolled;
  }

  void refreshPeriod(DateTime now) {
    final next = state.rolled(now);
    if (!identical(next, state)) _persist(next);
  }

  void _persist(Entitlements next) {
    state = next;
    _store.writeMap(LocalStore.kEntitlements, next.toJson());
  }

  /// Count a completed hosted read. Check availability before opening the camera.
  bool consumeAiScan() {
    final e = state.rolled();
    if (!e.canAiScan) {
      _persist(e);
      return false;
    }
    if (e.isPro) {
      _persist(e);
      return true;
    }
    // Spend bonus scans first so a rewarded ad feels immediately worthwhile.
    _persist(
      e.bonusScans > 0
          ? e.copyWith(bonusScans: e.bonusScans - 1)
          : e.copyWith(aiScansUsed: e.aiScansUsed + 1),
    );
    return true;
  }

  bool consumeAssistantReply() {
    final e = state.rolled();
    if (!e.canAskAssistant) {
      _persist(e);
      return false;
    }
    _persist(
      e.isPro
          ? e
          : e.copyWith(assistantRepliesUsed: e.assistantRepliesUsed + 1),
    );
    return true;
  }

  /// Shows a rewarded ad and grants scans only if it was actually watched.
  Future<bool> watchAdForScans() async {
    final earned = await RewardedAdService.instance.show();
    if (!earned) return false;
    final e = state.rolled();
    _persist(
      e.copyWith(bonusScans: e.bonusScans + AppConfig.rewardedScanBonus),
    );
    return true;
  }

  void _grant(DateTime until) {
    final current = state.proUntil;
    if (current != null && !until.isAfter(current)) return;
    state = state.rolled().copyWith(proUntil: until);
    _expiry?.cancel();
    _expiry = Timer(until.difference(DateTime.now()), () {
      state = state.rolled().copyWith(proUntil: null);
      unawaited(ref.read(billingProvider).restore(silent: true));
    });
  }
}

final billingProvider = ChangeNotifierProvider<BillingService>((ref) {
  final mobile =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  final api = mobile && AppConfig.billingEnabled
      ? ref.watch(apiProvider)
      : null;
  final billing = BillingService(
    api,
    (until) => ref.read(entitlementProvider.notifier)._grant(until),
  );
  unawaited(billing.init());
  return billing;
});

final entitlementProvider = NotifierProvider<EntitlementNotifier, Entitlements>(
  EntitlementNotifier.new,
);

/// Convenience for the many widgets that only care about the ad flag.
final showAdsProvider = Provider<bool>(
  (ref) =>
      !ref.watch(billingProvider.select((b) => b.starting)) &&
      ref.watch(entitlementProvider).showAds,
);
