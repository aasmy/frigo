import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/repositories/preferences_repository.dart';
import '../../core/services/notifications/notification_scheduler.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../l10n/strings.dart';
import '../motion/motion.dart';

Future<void> showReminders(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  useSafeArea: true,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: AppColors.background,
  sheetAnimationStyle: reduceMotion(context)
      ? AnimationStyle.noAnimation
      : null,
  builder: (sheet) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              sheet.strings.reminders,
              style: AppTypography.display(34),
            ),
          ),
          const SizedBox(height: 14),
          const ReminderControls(),
        ],
      ),
    ),
  ),
);

/// Both entry points read the same choices. Only enabling a reminder can
/// request permission, and a denial leaves both preferences unchanged.
class ReminderControls extends ConsumerStatefulWidget {
  const ReminderControls({super.key});
  @override
  ConsumerState<ReminderControls> createState() => _ReminderControlsState();
}

enum _Choice { expiry, dinner }

class _ReminderControlsState extends ConsumerState<ReminderControls> {
  bool _asking = false;
  _Choice? _denied;
  final _notice = GlobalKey();

  Future<void> _change(
    _Choice choice,
    bool value,
    ValueChanged<bool> save,
  ) async {
    if (_asking) return;
    if (!value) {
      save(false);
      return;
    }
    setState(() => _asking = true);
    final granted = await ref
        .read(notificationSchedulerProvider)
        .requestPermission();
    if (!mounted) return;
    setState(() {
      _asking = false;
      _denied = granted ? null : choice;
    });
    if (granted) {
      save(true);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final notice = _notice.currentContext;
        if (notice == null || !notice.mounted) return;
        Scrollable.ensureVisible(
          notice,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          duration: reduceMotion(notice)
              ? Duration.zero
              : const Duration(milliseconds: 220),
        );
      });
    }
  }

  Widget _feedback(BuildContext context) => Semantics(
    key: _notice,
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Text(
        context.strings.notificationsOff,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: AppColors.clay),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(preferencesProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          secondary: Icon(CupertinoIcons.bell, color: AppColors.textSecondary),
          title: Text(context.strings.useSoon),
          subtitle: Text(
            context.strings.summaryAt(
              const TimeOfDay(hour: 17, minute: 30).format(context),
            ),
          ),
          value: prefs.expiryNotifications,
          onChanged: _asking
              ? null
              : (next) => _change(
                  _Choice.expiry,
                  next,
                  (v) => ref
                      .read(preferencesProvider.notifier)
                      .update((p) => p.copyWith(expiryNotifications: v)),
                ),
        ),
        if (_denied == _Choice.expiry) _feedback(context),
        SwitchListTile(
          secondary: Icon(
            CupertinoIcons.moon_stars,
            color: AppColors.textSecondary,
          ),
          title: Text(context.strings.dinnerIdea),
          subtitle: Text(
            context.strings.kitchenAt(
              const TimeOfDay(hour: 18, minute: 0).format(context),
            ),
          ),
          value: prefs.dailyCookIdea,
          onChanged: _asking
              ? null
              : (next) => _change(
                  _Choice.dinner,
                  next,
                  (v) => ref
                      .read(preferencesProvider.notifier)
                      .update((p) => p.copyWith(dailyCookIdea: v)),
                ),
        ),
        if (_denied == _Choice.dinner) _feedback(context),
      ],
    );
  }
}
