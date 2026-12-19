import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/strings.dart';
import '../../config/app_config.dart';
import '../../models/inventory_item.dart';
import '../../models/user_preferences.dart';
import '../../repositories/inventory_repository.dart';
import '../../repositories/preferences_repository.dart';
import 'local_notification_service.dart';
import 'notification_service.dart';

/// Serialize native writes so a slower older plan cannot replace a newer one.
class NotificationScheduler {
  NotificationScheduler(this._service);
  final NotificationService _service;
  Future<void> _pending = Future.value();
  List<Reminder>? _saved;
  String? _locale;
  int _revision = 0;

  Future<void> sync({
    required UserPreferences prefs,
    required AppLocalizations strings,
    required List<InventoryItem> inventory,
    bool refresh = false,
  }) {
    if (kIsWeb || !AppConfig.notificationsEnabled) return Future.value();
    final revision = ++_revision;
    if (refresh) _saved = null;
    return _pending = _pending.then((_) async {
      if (revision != _revision) return;
      final reminders = NotificationCopy(
        strings,
      ).plan(inventory, prefs, DateTime.now());
      if (strings.localeName == _locale && listEquals(_saved, reminders)) {
        return;
      }
      _saved = null;
      try {
        await _service.replace(reminders, strings);
        if (revision == _revision) {
          _saved = reminders;
          _locale = strings.localeName;
        }
      } catch (e) {
        debugPrint('notification sync: $e');
      }
    });
  }

  Future<bool> requestPermission() => _service.requestPermission();
}

final notificationSchedulerProvider = Provider<NotificationScheduler>(
  (ref) => NotificationScheduler(LocalNotificationService.instance),
);

class NotificationSync extends ConsumerStatefulWidget {
  const NotificationSync({required this.child, super.key});
  final Widget child;
  @override
  ConsumerState<NotificationSync> createState() => _NotificationSyncState();
}

class _NotificationSyncState extends ConsumerState<NotificationSync> {
  late final AppLifecycleListener _lifecycle;
  bool _refresh = false;
  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => setState(() => _refresh = true),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(preferencesProvider);
    final inventory = ref.watch(inventoryProvider);
    final scheduler = ref.watch(notificationSchedulerProvider);
    final strings = context.strings;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      scheduler.sync(
        strings: strings,
        prefs: prefs,
        inventory: inventory,
        refresh: _refresh,
      );
      _refresh = false;
    });
    return widget.child;
  }
}
