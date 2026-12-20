import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../../core/config/app_config.dart';
import '../../core/repositories/entitlement_repository.dart';
import '../../core/providers/service_providers.dart';
import '../../core/services/ads/ads_config.dart';
import '../../core/services/ads/ads_service.dart';
import '../../core/services/ads/rewarded_ad_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/haptics.dart';
import '../../core/services/billing/billing_service.dart';
import '../../l10n/strings.dart';
import '../../shared/motion/motion.dart';

extension on BillingNotice {
  String label(AppLocalizations strings) => switch (this) {
    BillingNotice.oldIos => strings.oldIos,
    BillingNotice.storeDisconnected => strings.storeDisconnected,
    BillingNotice.storeUnavailable => strings.storeUnavailable,
    BillingNotice.pricesFailed => strings.pricesFailed,
    BillingNotice.startFailed => strings.startFailed,
    BillingNotice.noSubscription => strings.noSubscription,
    BillingNotice.restoreFailed => strings.restoreFailed,
    BillingNotice.pendingApproval => strings.pendingApproval,
    BillingNotice.purchaseFailed => strings.purchaseFailed,
    BillingNotice.expiredPlan => strings.expiredPlan,
    BillingNotice.activePlan => strings.activePlan,
    BillingNotice.verifyFailed => strings.verifyFailed,
    BillingNotice.finishFailed => strings.finishFailed,
  };
}

enum PaywallReason {
  outOfScans,
  outOfAssistant,
  browse;

  String body(BuildContext context) => switch (this) {
    PaywallReason.outOfScans => context.strings.refillScans,
    PaywallReason.outOfAssistant => context.strings.refillReplies,
    PaywallReason.browse => context.strings.proSummary,
  };
}

class PaywallScreen extends ConsumerStatefulWidget {
  const PaywallScreen({this.reason = PaywallReason.browse, super.key});

  final PaywallReason reason;

  /// Opens the paywall as a sheet. Returns true if the user left it as Pro.
  static Future<bool> show(
    BuildContext context, {
    PaywallReason reason = PaywallReason.browse,
  }) async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      useRootNavigator: true,
      useSafeArea: true,
      clipBehavior: Clip.antiAlias,
      sheetAnimationStyle: reduceMotion(context)
          ? AnimationStyle.noAnimation
          : null,
      backgroundColor: AppColors.background,
      builder: (sheet) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheet).height * .92,
        ),
        child: PaywallScreen(reason: reason),
      ),
    );
    return result ?? false;
  }

  @override
  ConsumerState<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends ConsumerState<PaywallScreen> {
  bool _rewardPending = false;
  bool _adError = false;

  @override
  void initState() {
    super.initState();
    if (widget.reason == PaywallReason.outOfScans) {
      RewardedAdService.instance.preload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final ent = ref.watch(entitlementProvider).rolled();

    final billing = ref.watch(billingProvider);
    ref.listen(entitlementProvider.select((e) => e.isPro), (before, active) {
      if (before == false &&
          active &&
          ModalRoute.of(context)?.isCurrent == true) {
        Haptics.success();
        Navigator.pop(context, true);
      }
    });

    final online = ref.watch(assistantAvailableProvider);
    final hosted = online || hasHostedProvider;
    final notice = billing.message?.label(context.strings);
    final offers = [?billing.monthly, ?billing.yearly];
    final busy = billing.busy || _rewardPending;
    final canBuy = !ent.isPro && billing.hasPlans;
    final canEarn =
        online &&
        !ent.isPro &&
        widget.reason == PaywallReason.outOfScans &&
        AdsService.instance.canRequestAds;
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: [
                _Header(active: ent.isPro),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 21, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        ent.isPro
                            ? (online
                                  ? context.strings.planBenefits
                                  : context.strings.proOffline)
                            : widget.reason.body(context),
                        style: text.bodyLarge,
                      ),
                      if (!online) ...[
                        const SizedBox(height: 12),
                        Text(
                          hasHostedProvider
                              ? context.strings.onlineFeaturesOff
                              : context.strings.onlineUnavailable,
                          style: text.bodyMedium?.copyWith(
                            color: AppColors.clay,
                          ),
                        ),
                      ],
                      if (!ent.isPro && (hosted || AdsConfig.enabled)) ...[
                        const SizedBox(height: 14),
                        _Comparison(hosted: hosted),
                      ],
                      if (canEarn) ...[
                        const SizedBox(height: 16),
                        OutlinedButton.icon(
                          icon: const Icon(CupertinoIcons.play_circle),
                          label: Text(
                            _rewardPending
                                ? context.strings.loadingAd
                                : context.strings.rewardScans(
                                    AppConfig.rewardedScanBonus,
                                  ),
                          ),
                          onPressed: busy ? null : _earnScans,
                        ),
                        if (_adError)
                          Text(
                            context.strings.adUnavailable,
                            style: text.bodyMedium?.copyWith(
                              color: AppColors.expired,
                            ),
                          ),
                      ],
                      const SizedBox(height: 20),
                      if (billing.starting)
                        _Notice(context.strings.checkingStore)
                      else if (!ent.isPro && billing.needsRestore)
                        _Notice(notice ?? context.strings.restoreCheck)
                      else if (!ent.isPro && !canBuy)
                        _Notice(notice ?? context.strings.noPlans)
                      else ...[
                        if (canBuy) ...[
                          Text(
                            context.strings.choosePlan.toUpperCase(),
                            style: AppTypography.caption,
                          ),
                          const SizedBox(height: 10),
                          for (final product in offers)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _Offer(
                                product: product,
                                onTap: busy
                                    ? null
                                    : () {
                                        Haptics.light();
                                        billing.buy(product);
                                      },
                              ),
                            ),
                        ],
                        if (notice != null && !ent.isPro)
                          _Notice(notice)
                        else if (billing.busy)
                          _Notice(context.strings.waitingStore),
                      ],
                      if (billing.available && !ent.isPro)
                        TextButton(
                          onPressed: busy ? null : () => billing.restore(),
                          child: Text(context.strings.restorePurchases),
                        ),
                      if (canBuy || ent.isPro)
                        Text(
                          context.strings.autoRenew,
                          textAlign: TextAlign.center,
                          style: text.bodySmall,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
            child: SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.pop(context, ent.isPro),
                child: Text(
                  ent.isPro
                      ? context.strings.done
                      : context.strings.continueFree,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _earnScans() async {
    setState(() {
      _rewardPending = true;
      _adError = false;
    });
    bool ok;
    try {
      ok = await ref.read(entitlementProvider.notifier).watchAdForScans();
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    if (ok) {
      Haptics.success();
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, false);
        return;
      }
    }
    setState(() {
      _rewardPending = false;
      if (!ok) _adError = true;
    });
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.active});
  final bool active;
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: Image.asset(
          'assets/illustrations/recipe_cover.webp',
          fit: BoxFit.cover,
          alignment: Alignment.centerRight,
          matchTextDirection: true,
          cacheWidth:
              (MediaQuery.sizeOf(context).width *
                      MediaQuery.devicePixelRatioOf(context))
                  .ceil()
                  .clamp(1, 1200),
          excludeFromSemantics: true,
        ),
      ),
      const Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: AlignmentDirectional.centerStart,
              end: AlignmentDirectional.centerEnd,
              colors: [Color(0xF015392B), Color(0xCC15392B), Color(0x0015392B)],
              stops: [0, .42, .88],
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(21, 53, 60, 23),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              active
                  ? context.strings.yourPlan.toUpperCase()
                  : context.strings.membership.toUpperCase(),
              style: AppTypography.caption.copyWith(color: AppColors.butter),
            ),
            const SizedBox(height: 5),
            Text(
              'Frigo Pro',
              style: AppTypography.display(46, color: AppColors.onInk),
            ),
          ],
        ),
      ),
      PositionedDirectional(
        top: 8,
        end: 10,
        child: IconButton.filled(
          style: IconButton.styleFrom(
            backgroundColor: AppColors.background,
            foregroundColor: AppColors.ink,
          ),
          onPressed: () => Navigator.pop(context, active),
          icon: const Icon(CupertinoIcons.xmark, size: 18),
          tooltip: context.strings.close,
        ),
      ),
    ],
  );
}

class _Comparison extends StatelessWidget {
  const _Comparison({required this.hosted});
  final bool hosted;
  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Table(
      columnWidths: const {
        0: FlexColumnWidth(1.16),
        1: FlexColumnWidth(1),
        2: FlexColumnWidth(1),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      border: const TableBorder(
        horizontalInside: BorderSide(color: AppColors.divider),
      ),
      children: [
        for (final (label, free, pro) in [
          ('', context.strings.tierFree.toUpperCase(), 'PRO'),
          if (hosted)
            (
              context.strings.smartScans,
              context.strings.monthlyAllowance(AppConfig.freeAiScansPerMonth),
              context.strings.unlimited,
            ),
          if (hosted)
            (
              context.strings.chatReplies,
              context.strings.dailyAllowance(
                AppConfig.freeAssistantRepliesPerDay,
              ),
              context.strings.unlimited,
            ),
          if (AdsConfig.enabled)
            (
              context.strings.bannerAds,
              context.strings.adsYes,
              context.strings.noAds,
            ),
        ])
          TableRow(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(label, style: text.titleSmall),
              ),
              Text(
                free,
                textAlign: TextAlign.center,
                style: label.isEmpty ? AppTypography.caption : text.bodySmall,
              ),
              Text(
                pro,
                textAlign: TextAlign.center,
                style: (label.isEmpty ? AppTypography.caption : text.titleSmall)
                    ?.copyWith(color: AppColors.primary),
              ),
            ],
          ),
      ],
    );
  }
}

class _Offer extends StatelessWidget {
  const _Offer({required this.product, required this.onTap});
  final ProductDetails product;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final price = context.strings.productName(product.price);
    return FilledButton(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              product.id == AppConfig.proYearlyId
                  ? context.strings.subscribeYear(price)
                  : context.strings.subscribeMonth(price),
              style: text.titleSmall?.copyWith(
                color: onTap == null
                    ? AppColors.textSecondary
                    : AppColors.onPrimary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          const Icon(Icons.arrow_forward_rounded, size: 18),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.useSoonSoft,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Text(
        message,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: AppColors.useSoon),
      ),
    ),
  );
}
