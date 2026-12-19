import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers/service_providers.dart';
import '../../core/services/ads/ads_config.dart';
import '../../core/services/ads/ads_service.dart';
import '../../core/services/ai/llm_client.dart';
import '../../core/repositories/entitlement_repository.dart';
import '../paywall/paywall_screen.dart';
import '../../core/repositories/inventory_repository.dart';
import '../../core/repositories/barcode_repository.dart';
import '../../core/repositories/preferences_repository.dart';
import '../../core/repositories/receipt_repository.dart';
import '../../core/routing/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/repositories/shopping_repository.dart';
import '../../l10n/strings.dart';
import '../../core/services/ai/ai_health.dart';
import '../../shared/motion/motion.dart';
import '../../shared/widgets/confirm_dialog.dart';
import '../../shared/widgets/reminder_switch.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(preferencesProvider);
    final inventory = ref.watch(inventoryProvider);
    final receipts = ref.watch(receiptsProvider);
    final text = Theme.of(context).textTheme;
    final aiOn = ref.watch(assistantAvailableProvider);

    final selected = aiOn ? prefs.aiProvider : AiProvider.offline;
    final ent = ref.watch(entitlementProvider).rolled();
    final count = ref.watch(shoppingNeedCountProvider);
    final hosted = AiProvider.values.where(providerConfigured).length > 1;
    final name = prefs.displayName;
    final stackCounts =
        MediaQuery.sizeOf(context).width - 40 <
        MediaQuery.textScalerOf(context).scale(15.5) * 16;
    final shortcuts = [
      _Shortcut(
        number: inventory.length,
        label: context.strings.inStock,
        onTap: () => context.go(Routes.kitchen),
        horizontal: stackCounts,
      ),
      _Shortcut(
        number: count,
        label: context.strings.shopping,
        onTap: () => context.push(Routes.shoppingList),
        horizontal: stackCounts,
      ),
      _Shortcut(
        number: receipts.length,
        label: context.strings.receipts,
        onTap: () => context.push(Routes.receiptHistory),
        horizontal: stackCounts,
      ),
    ];
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 36),
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.strings.profile.toUpperCase(),
                        style: AppTypography.caption,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        name == null || name.isEmpty
                            ? context.strings.yourKitchen
                            : name,
                        style: AppTypography.display(39),
                      ),
                    ],
                  ),
                ),
                IconButton.filledTonal(
                  onPressed: () => _editName(context, ref, name),
                  tooltip: context.strings.editName,
                  icon: const Icon(CupertinoIcons.pencil),
                ),
              ],
            ),
            const SizedBox(height: 22),
            Material(
              color: AppColors.primarySoft,
              clipBehavior: Clip.antiAlias,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(28),
                topRight: Radius.circular(28),
                bottomLeft: Radius.circular(8),
                bottomRight: Radius.circular(8),
              ),
              child: stackCounts
                  ? Column(
                      children: [
                        for (final (index, shortcut) in shortcuts.indexed) ...[
                          if (index > 0)
                            const Divider(
                              height: 1,
                              indent: 18,
                              endIndent: 18,
                              color: AppColors.primaryBorder,
                            ),
                          shortcut,
                        ],
                      ],
                    )
                  : IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (index, shortcut)
                              in shortcuts.indexed) ...[
                            if (index > 0) const _Rule(),
                            Expanded(child: shortcut),
                          ],
                        ],
                      ),
                    ),
            ),
            const SizedBox(height: 4),
            Material(
              color: AppColors.primary,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(8),
                  bottom: Radius.circular(24),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => PaywallScreen.show(context),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 15, 14, 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ent.isPro
                                  ? 'Frigo Pro'
                                  : context.strings.freePlan,
                              style: AppTypography.display(
                                23,
                                color: AppColors.onInk,
                              ),
                            ),
                            const SizedBox(height: 5),
                            DefaultTextStyle(
                              style: text.bodySmall!.copyWith(
                                color: AppColors.onPrimary,
                              ),
                              child: aiOn && !ent.isPro
                                  ? Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        AnimatedCounter(
                                          ent.scansLeft,
                                          format: context.strings.profileScans,
                                        ),
                                        AnimatedCounter(
                                          ent.assistantRepliesLeft,
                                          format:
                                              context.strings.profileReplies,
                                        ),
                                      ],
                                    )
                                  : Text(
                                      ent.isPro
                                          ? (aiOn
                                                ? context.strings.proHosted
                                                : context.strings.proOffline)
                                          : context.strings.offlineScans,
                                    ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (!ent.isPro)
                        Text(
                          context.strings.seePro,
                          style: text.labelLarge?.copyWith(
                            color: AppColors.butter,
                          ),
                        ),
                      const SizedBox(width: 5),
                      const Icon(
                        Icons.arrow_forward_ios_rounded,
                        size: 15,
                        color: AppColors.butter,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            _Section(context.strings.kitchen.toUpperCase()),
            _Link(
              icon: CupertinoIcons.slider_horizontal_3,
              label: context.strings.foodPreferences,
              subtitle:
                  '${context.strings.dietLabel(prefs.diet)} · ${context.strings.cookingLimit(prefs.maxCookingTime)}',
              onTap: () => context.push(Routes.preferences),
            ),
            _Link(
              icon: CupertinoIcons.plus_circle,
              label: context.strings.addItem,
              onTap: () => context.push(Routes.manualAdd),
            ),
            if (aiOn)
              _Link(
                icon: CupertinoIcons.chat_bubble_2,
                label: context.strings.askFrigo,
                onTap: () => context.push(Routes.assistant),
              ),
            _Section(context.strings.reminders.toUpperCase()),
            ReminderSwitch(
              icon: CupertinoIcons.bell,
              title: context.strings.useSoon,
              subtitle: context.strings.summaryAt(
                const TimeOfDay(hour: 17, minute: 30).format(context),
              ),
              value: prefs.expiryNotifications,
              onChanged: (v) => ref
                  .read(preferencesProvider.notifier)
                  .update((p) => p.copyWith(expiryNotifications: v)),
            ),
            ReminderSwitch(
              icon: CupertinoIcons.moon_stars,
              title: context.strings.dinnerIdea,
              subtitle: context.strings.kitchenAt(
                const TimeOfDay(hour: 18, minute: 0).format(context),
              ),
              value: prefs.dailyCookIdea,
              onChanged: (v) => ref
                  .read(preferencesProvider.notifier)
                  .update((p) => p.copyWith(dailyCookIdea: v)),
            ),
            _Section(context.strings.privacyData.toUpperCase()),
            if (hosted)
              _Link(
                icon: CupertinoIcons.doc_text_viewfinder,
                label: context.strings.readingMode,
                subtitle: _mode(context.strings, selected),
                onTap: () => _pickProvider(context, ref, selected),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(_privacy(context, selected), style: text.bodyMedium),
            ),
            if (aiOn)
              ListenableBuilder(
                listenable: AiHealth.instance,
                builder: (context, _) {
                  final health = AiHealth.instance;
                  return Text(
                    health.degraded
                        ? context.strings.requestFailed
                        : health.lastSuccessAt == null
                        ? context.strings.noRequests
                        : context.strings.lastResponse(
                            context.strings.dateLabel(health.lastSuccessAt!),
                            TimeOfDay.fromDateTime(
                              health.lastSuccessAt!,
                            ).format(context),
                          ),
                    style: text.bodySmall,
                  );
                },
              ),
            if (AdsConfig.enabled)
              ListenableBuilder(
                listenable: AdsService.instance,
                builder: (context, _) =>
                    AdsService.instance.privacyOptionsRequired
                    ? _Link(
                        icon: CupertinoIcons.hand_raised,
                        label: context.strings.adPrivacy,
                        onTap: AdsService.instance.showPrivacyOptions,
                      )
                    : const SizedBox.shrink(),
              ),
            if (AdsConfig.enabled && AdsConfig.usingTestUnits)
              ListTile(
                leading: const Icon(CupertinoIcons.info_circle),
                title: Text(context.strings.testAds),
                subtitle: Text(context.strings.testAdsNote),
              ),
            _Link(
              icon: CupertinoIcons.archivebox,
              label: context.strings.manageLocal,
              onTap: () => _data(context, ref),
            ),
          ],
        ),
      ),
    );
  }

  String _mode(AppLocalizations strings, AiProvider p) =>
      p == AiProvider.offline
      ? strings.onDevice
      : p.supportsVision
      ? strings.photoBackup
      : strings.textOnly;

  String _privacy(BuildContext context, AiProvider p) {
    if (p == AiProvider.offline) {
      return context.strings.localPrivacy;
    }
    final photos = p.supportsVision
        ? context.strings.photoPrivacy
        : context.strings.textPrivacy;
    return context.strings.hostedPrivacy(photos);
  }

  Future<void> _pickProvider(
    BuildContext context,
    WidgetRef ref,
    AiProvider current,
  ) async {
    final choice = await showModalBottomSheet<AiProvider>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      sheetAnimationStyle: reduceMotion(context)
          ? AnimationStyle.noAnimation
          : null,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                context.strings.readingMode,
                style: AppTypography.display(30),
              ),
              const SizedBox(height: 12),
              for (final p in AiProvider.values.where(providerConfigured))
                ListTile(
                  selected: current == p,
                  title: Text(_mode(context.strings, p)),
                  subtitle: Text(_privacy(context, p)),
                  trailing: current == p
                      ? const Icon(CupertinoIcons.checkmark_circle_fill)
                      : null,
                  onTap: () => Navigator.pop(sheet, p),
                ),
            ],
          ),
        ),
      ),
    );
    if (choice != null && context.mounted) {
      ref
          .read(preferencesProvider.notifier)
          .update((p) => p.copyWith(aiProvider: choice));
    }
  }

  Future<void> _editName(
    BuildContext context,
    WidgetRef ref,
    String? current,
  ) async {
    var name = current ?? '';
    final result = await showDialog<String>(
      context: context,
      animationStyle: reduceMotion(context) ? AnimationStyle.noAnimation : null,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text(context.strings.yourName, style: AppTypography.display(27)),
        content: TextFormField(
          initialValue: name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            hintText: context.strings.firstName,
            helperMaxLines: 3,
            helperText: context.strings.blankName,
          ),
          onChanged: (v) => name = v,
          onFieldSubmitted: (v) => Navigator.pop(dialog, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(context.strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, name.trim()),
            child: Text(context.strings.save),
          ),
        ],
      ),
    );
    if (result != null && context.mounted) {
      ref
          .read(preferencesProvider.notifier)
          .setDisplayName(result.isEmpty ? null : result);
    }
  }

  Future<void> _data(BuildContext context, WidgetRef ref) async {
    final hasCodes = ref.read(barcodeNamesProvider).isNotEmpty;
    final items = ref.read(inventoryProvider).length;
    final receipts = ref.read(receiptsProvider).length;
    final choice = await showModalBottomSheet<_Action>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      sheetAnimationStyle: reduceMotion(context)
          ? AnimationStyle.noAnimation
          : null,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.strings.localData, style: AppTypography.display(32)),
              const SizedBox(height: 16),
              for (final a in _Action.values)
                if ((a != _Action.demo || kDebugMode) &&
                    (a != _Action.kitchen || items > 0 || hasCodes) &&
                    (a != _Action.receipts || receipts > 0))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      a.labels(context.strings).title,
                      style: const TextStyle(color: AppColors.expired),
                    ),
                    subtitle: Text(a.labels(context.strings).description),
                    onTap: () => Navigator.pop(sheet, a),
                  ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    final labels = choice.labels(context.strings);
    final ok = await confirmDestructive(
      context,
      title: context.strings.confirmTitle(labels.title),
      message: context.strings.cannotUndo(labels.description),
      confirmLabel: labels.confirm,
      cancelLabel: context.strings.cancel,
    );
    if (!context.mounted || !ok) return;
    switch (choice) {
      case _Action.receipts:
        ref.read(receiptsProvider.notifier).clear();
      case _Action.kitchen:
        ref.read(inventoryProvider.notifier).clear();
        ref.read(barcodeNamesProvider.notifier).clear();
      case _Action.demo:
        ref.read(inventoryProvider.notifier).resetToDemo();
      case _Action.profile:
        ref.read(receiptsProvider.notifier).clear();
        ref.read(inventoryProvider.notifier).clear();
        ref.read(barcodeNamesProvider.notifier).clear();
        ref.read(preferencesProvider.notifier).reset();
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(labels.done)));
  }
}

enum _Action {
  receipts,
  kitchen,
  profile,
  demo;

  ({String title, String description, String confirm, String done}) labels(
    AppLocalizations strings,
  ) => switch (this) {
    receipts => (
      title: strings.deleteReceipts,
      description: strings.deleteReceiptsNote,
      confirm: strings.delete,
      done: strings.historyDeleted,
    ),
    kitchen => (
      title: strings.clearKitchen,
      description: strings.clearKitchenNote,
      confirm: strings.clearData,
      done: strings.kitchenCleared,
    ),
    profile => (
      title: strings.resetProfile,
      description: strings.resetProfileNote,
      confirm: strings.resetData,
      done: strings.profileReset,
    ),
    demo => (
      title: strings.loadSample,
      description: strings.replaceStock,
      confirm: strings.replaceData,
      done: strings.sampleLoaded,
    ),
  };
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({
    required this.number,
    required this.label,
    required this.onTap,
    required this.horizontal,
  });
  final int number;
  final String label;
  final VoidCallback onTap;
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    final count = AnimatedCounter(
      number,
      style: AppTypography.display(
        horizontal ? 26 : 34,
        color: AppColors.primary,
      ),
    );
    final title = Text(
      label,
      style: Theme.of(context).textTheme.labelLarge,
      textAlign: horizontal ? TextAlign.start : TextAlign.center,
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: horizontal
            ? const EdgeInsets.symmetric(horizontal: 18, vertical: 10)
            : const EdgeInsets.fromLTRB(4, 17, 4, 16),
        child: horizontal
            ? Row(
                children: [
                  Expanded(child: title),
                  const SizedBox(width: 10),
                  count,
                ],
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [count, const SizedBox(height: 3), title],
              ),
      ),
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule();
  @override
  Widget build(BuildContext context) => const VerticalDivider(
    width: 1,
    indent: 22,
    endIndent: 22,
    color: AppColors.primaryBorder,
  );
}

class _Section extends StatelessWidget {
  const _Section(this.title);
  final String title;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 30),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: AppTypography.caption),
        const SizedBox(height: 10),
        const Divider(height: 1),
      ],
    ),
  );
}

class _Link extends StatelessWidget {
  const _Link({
    required this.icon,
    required this.label,
    required this.onTap,
    this.subtitle,
  });
  final IconData icon;
  final String label;
  final String? subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: AppColors.primary),
    title: Text(label),
    subtitle: subtitle == null ? null : Text(subtitle!),
    trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
    onTap: onTap,
  );
}
