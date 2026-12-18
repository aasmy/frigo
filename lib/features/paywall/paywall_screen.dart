import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../../core/config/app_config.dart';
import '../../core/repositories/entitlement_repository.dart';
import '../../core/services/ads/ads_service.dart';
import '../../core/services/ads/rewarded_ad_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/haptics.dart';
import '../../shared/motion/motion.dart';

enum PaywallReason {
  outOfScans,
  outOfAssistant,
  browse;

  String get body => switch (this) {
    PaywallReason.outOfScans =>
      'Your free AI scans refill next month. You can still scan on this device.',
    PaywallReason.outOfAssistant =>
      'Your free replies refill tomorrow. Recipes and shopping stay free.',
    PaywallReason.browse =>
      'Track groceries, get reminders and cook from your kitchen for free. Pro adds unlimited AI and removes ads.',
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
  String? _adError;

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

    final offers = [?billing.monthly, ?billing.yearly];
    final busy = billing.busy || _rewardPending;
    final canBuy =
        !ent.isPro &&
        billing.available &&
        !billing.starting &&
        !billing.needsRestore &&
        offers.isNotEmpty;
    final canEarn =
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
                            ? 'Your plan is active. You have unlimited AI scans and replies, with no ads.'
                            : widget.reason.body,
                        style: text.bodyLarge,
                      ),
                      if (!ent.isPro) ...[
                        const SizedBox(height: 20),
                        const _Comparison(),
                      ],
                      if (canEarn) ...[
                        const SizedBox(height: 16),
                        OutlinedButton.icon(
                          icon: const Icon(CupertinoIcons.play_circle),
                          label: Text(
                            _rewardPending
                                ? 'Loading ad…'
                                : 'Watch an ad for ${AppConfig.rewardedScanBonus} more scans',
                          ),
                          onPressed: busy ? null : _earnScans,
                        ),
                        if (_adError != null)
                          Text(
                            _adError!,
                            style: text.bodyMedium?.copyWith(
                              color: AppColors.expired,
                            ),
                          ),
                      ],
                      const SizedBox(height: 20),
                      if (billing.starting)
                        const _Notice('Checking the store…')
                      else if (!ent.isPro && billing.needsRestore)
                        _Notice(
                          billing.message ??
                              'Restore purchases to check your subscription.',
                        )
                      else if (!ent.isPro && !canBuy)
                        _Notice(
                          billing.message ??
                              'Subscriptions are not available yet. Your free plan stays active.',
                        )
                      else ...[
                        if (canBuy) ...[
                          const Text(
                            'CHOOSE A PLAN',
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
                        if (billing.message != null && !ent.isPro)
                          _Notice(billing.message!)
                        else if (billing.busy)
                          const _Notice('Waiting for the store…'),
                      ],
                      if (billing.available && !ent.isPro)
                        TextButton(
                          onPressed: busy ? null : () => billing.restore(),
                          child: const Text('Restore purchases'),
                        ),
                      if (canBuy || ent.isPro)
                        Text(
                          'Subscriptions renew automatically. Manage or cancel in your store account.',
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
                child: Text(ent.isPro ? 'Done' : 'Continue for free'),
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
      _adError = null;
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
      if (!ok) _adError = 'No ad available right now. Try again later.';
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
              colors: [Color(0xF015392B), Color(0xCC15392B), Color(0x0015392B)],
              stops: [0, .42, .88],
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(21, 53, 60, 23),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              active ? 'YOUR PLAN' : 'MEMBERSHIP',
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
      Positioned(
        top: 8,
        right: 10,
        child: IconButton.filled(
          style: IconButton.styleFrom(
            backgroundColor: AppColors.background,
            foregroundColor: AppColors.ink,
          ),
          onPressed: () => Navigator.pop(context, active),
          icon: const Icon(CupertinoIcons.xmark, size: 18),
          tooltip: 'Close',
        ),
      ),
    ],
  );
}

class _Comparison extends StatelessWidget {
  const _Comparison();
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
        for (final (label, free, pro) in const [
          ('', 'FREE', 'PRO'),
          ('AI scans', '${AppConfig.freeAiScansPerMonth} / month', 'Unlimited'),
          (
            'Chat replies',
            '${AppConfig.freeAssistantRepliesPerDay} / day',
            'Unlimited',
          ),
          ('Banner ads', 'Yes', 'None'),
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
    final period = product.id == AppConfig.proYearlyId ? 'year' : 'month';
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
              'Subscribe for ${product.price} / $period',
              style: text.titleSmall?.copyWith(
                color: onTap == null
                    ? AppColors.textSecondary
                    : AppColors.onPrimary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          const Icon(CupertinoIcons.arrow_right, size: 18),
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
