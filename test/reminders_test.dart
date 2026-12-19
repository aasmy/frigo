import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/inventory_item.dart';
import 'package:pantry_ai/core/models/user_preferences.dart';
import 'package:pantry_ai/core/services/notifications/notification_scheduler.dart';
import 'package:pantry_ai/core/services/notifications/notification_service.dart';
import 'package:pantry_ai/l10n/strings.dart';

class _Queue implements NotificationService {
  final calls = <List<Reminder>>[];
  final first = Completer<void>();
  bool fail = false;
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<void> replace(
    List<Reminder> reminders,
    AppLocalizations strings,
  ) async {
    calls.add(reminders);
    if (calls.length == 1) await first.future;
    if (fail) throw StateError('unavailable');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const prefs = UserPreferences(expiryNotifications: true, dailyCookIdea: true);

  test('reminders require opt-in and preserve each stored choice', () {
    const fresh = UserPreferences();
    expect(fresh.dailyCookIdea, isFalse);
    expect(fresh.expiryNotifications, isFalse);
    expect(UserPreferences.fromJson({}).expiryNotifications, isFalse);
    expect(UserPreferences.fromJson({}).dailyCookIdea, isFalse);
    final saved = UserPreferences.fromJson(
      fresh.copyWith(expiryNotifications: true).toJson(),
    );
    expect(saved.expiryNotifications, isTrue);
    expect(saved.dailyCookIdea, isFalse);
    expect(UserPreferences.fromJson(prefs.toJson()).dailyCookIdea, isTrue);
  });
  final now = DateTime(2026, 12, 31, 17, 45);
  final item = InventoryItem(
    id: 'milk',
    name: 'Milk',
    category: FoodCategory.dairy,
    storageLocation: StorageLocation.fridge,
    quantity: 1,
    unit: 'L',
    purchaseDate: now,
    estimatedExpirationDate: DateTime(2027, 1, 1),
  );
  late AppLocalizations en;
  setUp(
    () async => en = await AppLocalizations.delegate.load(const Locale('en')),
  );

  test('each message uses groceries valid on its delivery date', () {
    final later = item.copyWith(
      normalizedName: 'Bread',
      estimatedExpirationDate: DateTime(2027, 1, 5),
    );
    final plan = NotificationCopy(en).plan([item, later], prefs, now);
    expect(plan.every((r) => r.when.isAfter(now)), isTrue);
    expect(plan.where((r) => !r.dinner).map((r) => r.when), [
      for (final d in [1, 3, 4, 5]) DateTime(2027, 1, d, 17, 30),
    ]);
    expect(plan.where((r) => r.dinner), hasLength(6));
    expect(
      plan.singleWhere((r) => r.when == DateTime(2027, 1, 2, 18)).body,
      en.dinnerReminder,
    );
    expect(
      plan
          .where((r) => r.when.day >= 2 && r.when.year == 2027)
          .any((r) => r.body.contains('Milk')),
      isFalse,
    );
    expect(
      plan.singleWhere((r) => r.when == DateTime(2026, 12, 31, 18)).body,
      contains('Milk'),
    );
  });
  test('no stale named food, duplicate days or reminders after disabling', () {
    final copy = NotificationCopy(en);
    final frozen = item.copyWith(storageLocation: StorageLocation.freezer);
    final expired = item.copyWith(
      estimatedExpirationDate: DateTime(2026, 12, 30),
    );
    expect(copy.plan([expired], prefs, now), isEmpty);
    expect(
      copy.plan(
        [item],
        prefs.copyWith(expiryNotifications: false, dailyCookIdea: false),
        now,
      ),
      isEmpty,
    );
    expect(
      copy
          .plan([frozen], prefs, now)
          .every((r) => r.dinner && r.body == en.dinnerReminder),
      isTrue,
    );
    final many = [
      for (var day = 1; day < 80; day++)
        item.copyWith(estimatedExpirationDate: DateTime(2027, 1, day)),
    ];
    final plan = copy.plan(many, prefs, now);
    expect(plan, hasLength(60));
    expect(plan.map((r) => r.when).toSet(), hasLength(60));
    expect(copy.plan([item], prefs, DateTime(2027, 1, 1, 18)), isEmpty);
  });
  test(
    'slow writes cannot restore a cleared kitchen and failures can retry',
    () async {
      final service = _Queue();
      final scheduler = NotificationScheduler(service);
      Future<void> sync(List<InventoryItem> items) =>
          scheduler.sync(prefs: prefs, strings: en, inventory: items);
      final food = item.copyWith(
        estimatedExpirationDate: DateTime.now().add(const Duration(days: 2)),
      );
      final first = sync([food]);
      await Future<void>.delayed(Duration.zero);
      final last = sync([]);
      expect(service.calls, hasLength(1));
      service.first.complete();
      await Future.wait([first, last]);
      expect(service.calls.last, isEmpty);
      await sync([]);
      expect(service.calls, hasLength(2));
      service.fail = true;
      await sync([food]);
      service.fail = false;
      await sync([food]);
      expect(service.calls, hasLength(4));
    },
  );
}
