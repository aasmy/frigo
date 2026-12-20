import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/routing/route_names.dart';
import '../../core/services/ads/ads_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import '../../l10n/strings.dart';
import '../../shared/widgets/confirm_dialog.dart';
import '../../shared/widgets/loading_receipt_state.dart';
import '../../core/repositories/entitlement_repository.dart';
import '../paywall/paywall_screen.dart';
import '../../shared/widgets/frigo_illustration.dart';
import '../../shared/widgets/primary_button.dart';
import '../../shared/motion/success_check.dart';
import '../../shared/motion/motion.dart';
import 'controller/scan_controller.dart';
import 'receipt_confirmation_screen.dart';

/// The whole Scan → Processing → Confirmation → Done flow lives here and is
/// driven entirely by [scanControllerProvider], so there are no navigation
/// races between async steps.
class ScanScreen extends ConsumerStatefulWidget {
  const ScanScreen({super.key, this.recovered});
  final RecoveredReceipt? recovered;

  @override
  ConsumerState<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends ConsumerState<ScanScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final s = ref.read(scanControllerProvider);
      final controller = ref.read(scanControllerProvider.notifier);
      if (s is! ScanIdle) controller.reset();
      final pick = widget.recovered;
      if (pick != null) controller.resumePick(pick);
    });
  }

  Future<void> _close() async {
    final state = ref.read(scanControllerProvider);
    if (state is ScanReview && state.needsDiscardCheck) {
      final strings = context.strings;
      final discard = await confirmDestructive(
        context,
        title: strings.discardReviewTitle,
        message: state.hosted
            ? strings.discardHostedReview
            : strings.discardReview,
        confirmLabel: strings.discardReceipt,
        cancelLabel: strings.keepReviewing,
      );
      if (!mounted || !discard || ref.read(scanControllerProvider) != state) {
        return;
      }
    }
    ref.read(scanControllerProvider.notifier).reset();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.home);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(scanControllerProvider);
    final controller = ref.read(scanControllerProvider.notifier);

    final protect = state is ScanReview && state.needsDiscardCheck;
    return PopScope(
      canPop: !protect,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && protect) {
          _close();
        } else if (didPop && ref.read(scanControllerProvider) is! ScanIdle) {
          controller.reset();
        }
      },
      child: _page(context, state, controller),
    );
  }

  Widget _page(
    BuildContext context,
    ScanState state,
    ScanController controller,
  ) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: switch (state) {
          ScanIdle() ||
          ScanProcessing() ||
          ScanError() => AppColors.useSoonSoft,
          _ => AppColors.background,
        },
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          icon: const Icon(CupertinoIcons.xmark),
          onPressed: _close,
        ),
        title: Text(switch (state) {
          ScanReview() => context.strings.checkReceipt,
          ScanComplete() => context.strings.receiptSaved,
          _ => context.strings.receiptScan,
        }, style: AppTypography.caption),
      ),
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: reduceMotion(context) ? Duration.zero : AppMotion.base,
          switchInCurve: AppMotion.enter,
          layoutBuilder: (current, _) => current ?? const SizedBox.shrink(),
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, 0.03),
                end: Offset.zero,
              ).animate(anim),
              child: child,
            ),
          ),
          child: KeyedSubtree(
            key: ValueKey(state.runtimeType),
            child: switch (state) {
              ScanIdle() => _IdleView(
                onCamera: () => controller.start(ScanSource.camera),
                onGallery: () => controller.start(ScanSource.gallery),
                onDemo: () => controller.start(ScanSource.demo),
              ),
              ScanProcessing(:final step) => LoadingReceiptState(
                message: switch (step) {
                  ScanStep.opening => context.strings.openingReceipt,
                  ScanStep.reading => context.strings.readingItems,
                  ScanStep.finding => context.strings.findingFood,
                  ScanStep.saving => context.strings.addingToKitchen,
                },
                progress: step.progress,
              ),
              ScanReview() => const ReceiptConfirmationScreen(),
              ScanError(:final issue, :final canRetry, :final newPhoto) =>
                _ErrorView(
                  retryLabel: switch (newPhoto) {
                    ScanSource.camera => context.strings.takePhoto,
                    ScanSource.gallery => context.strings.choosePhoto,
                    _ => context.strings.tryAgain,
                  },
                  message: switch (issue) {
                    ScanIssue.camera => context.strings.cameraError,
                    ScanIssue.gallery => context.strings.galleryError,
                    ScanIssue.unreadable => context.strings.tooLittleText,
                    ScanIssue.noFood => context.strings.noGroceries,
                    ScanIssue.photo => context.strings.openPhotoError,
                    ScanIssue.phoneOnly => context.strings.receiptPhoneOnly,
                    ScanIssue.failed => context.strings.readFailure,
                  },
                  canRetry: canRetry,
                  onGallery: issue == ScanIssue.camera
                      ? () => controller.start(ScanSource.gallery)
                      : null,
                  onSample: issue == ScanIssue.phoneOnly
                      ? () => controller.start(ScanSource.demo)
                      : null,
                  onRetry: controller.retry,
                  onAnother: controller.reset,
                  onManual: () {
                    controller.reset();
                    context.pushReplacement(Routes.manualAdd);
                  },
                ),
              ScanQuotaExhausted() => _QuotaView(
                onUpgrade: () async {
                  final changed = await PaywallScreen.show(
                    context,
                    reason: PaywallReason.outOfScans,
                  );
                  if (!context.mounted) return;
                  if (changed ||
                      ref.read(entitlementProvider).rolled().canAiScan) {
                    controller.retry();
                  }
                },
                onLocal: controller.readLocally,
              ),
              ScanComplete(:final addedCount, :final merchant) => _SuccessView(
                addedCount: addedCount,
                merchant: merchant,
                onUndo: controller.undoImport,
                onDone: () {
                  controller.reset();
                  context.go(Routes.kitchen);
                },
              ),
            },
          ),
        ),
      ),
    );
  }
}

class _IdleView extends StatelessWidget {
  const _IdleView({
    required this.onCamera,
    required this.onGallery,
    required this.onDemo,
  });
  final VoidCallback onCamera, onGallery, onDemo;

  @override
  Widget build(BuildContext context) => ListView(
    children: [
      const ReceiptGuide(),
      Padding(
        padding: const EdgeInsets.fromLTRB(22, 30, 22, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.strings.scanAReceipt,
              style: AppTypography.display(39),
            ),
            const SizedBox(height: 12),
            Text(
              context.strings.scanInstructions,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 26),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: AppColors.clay),
              onPressed: onCamera,
              icon: const Icon(CupertinoIcons.camera),
              label: Text(context.strings.takePhoto),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onGallery,
              icon: const Icon(CupertinoIcons.photo),
              label: Text(context.strings.choosePhoto),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: onDemo,
              child: Text(context.strings.sampleReceipt),
            ),
          ],
        ),
      ),
    ],
  );
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.message,
    required this.retryLabel,
    required this.canRetry,
    required this.onGallery,
    required this.onRetry,
    required this.onSample,
    required this.onAnother,
    required this.onManual,
  });
  final String message, retryLabel;
  final bool canRetry;
  final VoidCallback? onGallery;
  final VoidCallback? onSample;
  final VoidCallback onRetry, onAnother, onManual;

  @override
  Widget build(BuildContext context) => ListView(
    children: [
      const ReceiptGuide(),
      Padding(
        padding: const EdgeInsets.fromLTRB(22, 28, 22, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.strings.scanPaused,
              style: AppTypography.display(36, color: AppColors.clay),
            ),
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
            const SizedBox(height: 26),
            if (onGallery != null) ...[
              PrimaryButton(
                label: context.strings.choosePhoto,
                onPressed: onGallery!,
              ),
              const SizedBox(height: 12),
            ] else if (onSample != null) ...[
              PrimaryButton(
                label: context.strings.sampleReceipt,
                onPressed: onSample!,
              ),
              const SizedBox(height: 12),
            ] else if (canRetry) ...[
              PrimaryButton(label: retryLabel, onPressed: onRetry),
              const SizedBox(height: 12),
            ],
            OutlinedButton(
              onPressed: onAnother,
              child: Text(context.strings.scanOptions),
            ),
            TextButton(
              onPressed: onManual,
              child: Text(context.strings.addManually),
            ),
          ],
        ),
      ),
    ],
  );
}

class _QuotaView extends ConsumerWidget {
  const _QuotaView({required this.onUpgrade, required this.onLocal});
  final VoidCallback onUpgrade, onLocal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasPlans = ref.watch(
      billingProvider.select((billing) => billing.hasPlans),
    );
    final now = DateTime.now();
    final reset = context.strings.dateLabel(DateTime(now.year, now.month + 1));
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 16),
      children: [
        Container(
          decoration: const BoxDecoration(
            color: AppColors.primarySoft,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(24),
              bottomRight: Radius.circular(54),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(22, 26, 22, 30),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.strings.freeScans, style: AppTypography.caption),
              const SizedBox(height: 6),
              Text(
                context.strings.noneLeft,
                style: AppTypography.display(58, color: AppColors.primary),
              ),
              const SizedBox(height: 12),
              Text(
                context.strings.scanRenewal(reset),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
          ),
        ),
        const SizedBox(height: 32),
        Text(context.strings.keepScanning, style: AppTypography.display(33)),
        const SizedBox(height: 12),
        Text(
          context.strings.localInstructions,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        const SizedBox(height: 28),
        PrimaryButton(
          label: context.strings.readLocally,
          icon: CupertinoIcons.device_phone_portrait,
          onPressed: onLocal,
        ),
        ListenableBuilder(
          listenable: AdsService.instance,
          builder: (context, child) =>
              hasPlans || AdsService.instance.canRequestAds
              ? child!
              : const SizedBox.shrink(),
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: OutlinedButton(
              onPressed: onUpgrade,
              child: Text(context.strings.moreScans),
            ),
          ),
        ),
        TextButton(
          onPressed: () => context.pushReplacement(Routes.manualAdd),
          child: Text(context.strings.addManually),
        ),
      ],
    );
  }
}

class _SuccessView extends StatelessWidget {
  const _SuccessView({
    required this.addedCount,
    required this.merchant,
    required this.onUndo,
    required this.onDone,
  });
  final int addedCount;
  final String merchant;
  final VoidCallback onUndo, onDone;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ListView(
      children: [
        Stack(
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.only(
                bottomLeft: Radius.circular(62),
              ),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Image.asset(
                  FrigoArt.scanSuccess.path,
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  cacheWidth:
                      (MediaQuery.sizeOf(context).width *
                              MediaQuery.devicePixelRatioOf(context))
                          .ceil()
                          .clamp(1, 1200),
                ),
              ),
            ),
            const Positioned(
              bottom: 0,
              right: 0,
              left: 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00FAF8F0), AppColors.background],
                  ),
                ),
                child: SizedBox(height: 60),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const SuccessCheck(size: 26),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      merchant.trim().isEmpty
                          ? context.strings.receiptSaved
                          : merchant.toUpperCase(),
                      style: AppTypography.caption,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              AnimatedCounter(
                addedCount,
                format: context.strings.itemsAdded,
                style: AppTypography.display(41),
              ),
              const SizedBox(height: 10),
              Text(context.strings.afterScan, style: text.bodyLarge),
              const SizedBox(height: 32),
              PrimaryButton(
                label: context.strings.seeKitchen,
                onPressed: onDone,
              ),
              const SizedBox(height: 6),
              TextButton.icon(
                onPressed: onUndo,
                icon: const Icon(Icons.undo_rounded, size: 19),
                label: Text(
                  context.strings.undoImport,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
