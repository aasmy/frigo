import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../../l10n/strings.dart';
import 'notification_service.dart';

/// Real scheduling backend for the two reminders Frigo promises.
///
/// Policy over volume: at most two notifications a day — one expiry summary
/// and one cook idea — both delivered in the early evening, when there is
/// still time to actually do something about them.
class LocalNotificationService implements NotificationService {
  LocalNotificationService._();
  static final LocalNotificationService instance = LocalNotificationService._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  bool _permitted = false;

  bool get permitted => _permitted;

  Future<void> init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      const InitializationSettings(
        android: android,
        iOS: darwin,
        macOS: darwin,
      ),
    );
    _ready = true;
  }

  /// Asks for permission the first time a reminder is switched on — never at
  /// launch, so the prompt always has visible context.
  @override
  Future<bool> requestPermission() async {
    try {
      await init();
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        _permitted = await android.requestNotificationsPermission() ?? false;
        return _permitted;
      }
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (ios != null) {
        _permitted =
            await ios.requestPermissions(
              alert: true,
              badge: true,
              sound: true,
            ) ??
            false;
        return _permitted;
      }
    } catch (e) {
      debugPrint('notification permission: $e');
      return false;
    }
    _permitted = true; // desktop / test platforms
    return _permitted;
  }

  @override
  Future<void> replace(
    List<Reminder> reminders,
    AppLocalizations strings,
  ) async {
    await init();
    var zone = tz.local;
    try {
      zone = tz.getLocation(await FlutterTimezone.getLocalTimezone());
      tz.setLocalLocation(zone);
    } catch (_) {
      // Keep the last resolved location if the platform reports an unknown zone.
    }
    // Keep stable slots from one launch to the next. Stop the former
    // repeating alarms (1001 and 1002) on the first sync after upgrading.
    final pending = await _plugin.pendingNotificationRequests();
    int slot(Reminder reminder) {
      final date = reminder.when;
      final day = DateTime.utc(
        date.year,
        date.month,
        date.day,
      ).difference(DateTime.utc(1970)).inDays;
      return 10000000 + day * 2 + (reminder.dinner ? 1 : 0);
    }

    final slots = <int, Reminder>{
      for (final reminder in reminders) slot(reminder): reminder,
    };
    String signature(Reminder r) =>
        '${zone.name}|${r.when.toIso8601String()}|${strings.localeName}|${r.dinner}';
    for (final request in pending) {
      final id = request.id;
      if (id != 1001 && id != 1002 && (id < 10000000 || id >= 11000000)) {
        continue;
      }
      final next = slots[id];
      if (next != null &&
          request.payload == signature(next) &&
          request.body == next.body) {
        slots.remove(id);
      } else {
        await _plugin.cancel(id);
      }
    }
    for (final entry in slots.entries) {
      final reminder = entry.value;
      final t = reminder.when;
      final when = tz.TZDateTime(
        zone,
        t.year,
        t.month,
        t.day,
        t.hour,
        t.minute,
      );
      if (!when.isAfter(tz.TZDateTime.now(zone))) continue;
      final dinner = reminder.dinner;
      await _plugin.zonedSchedule(
        entry.key,
        dinner ? strings.tonightIdea : strings.useTheseSoon,
        reminder.body,
        when,
        NotificationDetails(
          android: AndroidNotificationDetails(
            dinner ? 'cook_idea' : 'expiry',
            dinner ? strings.dinnerChannel : strings.expiryChannel,
            channelDescription: dinner
                ? strings.dinnerChannelNote
                : strings.expirySummaryNote,
            styleInformation: BigTextStyleInformation(reminder.body),
          ),
          iOS: const DarwinNotificationDetails(),
          macOS: const DarwinNotificationDetails(),
        ),
        payload: signature(reminder),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}
