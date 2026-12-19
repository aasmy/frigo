import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/providers/service_providers.dart';
import 'package:pantry_ai/core/repositories/inventory_repository.dart';
import 'package:pantry_ai/core/services/local_day.dart';
import 'package:pantry_ai/core/services/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('midnight refreshes open inventory once without writing items', (
    tester,
  ) async {
    var now = DateTime(2026, 12, 31, 23, 59, 59);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(LocalStore(prefs)),
        localClockProvider.overrideWithValue(() => now),
      ],
    );
    try {
      var refreshed = 0;
      container.listen(inventoryProvider, (_, _) => refreshed++);
      container.listen(localDayProvider, (_, day) {
        container.read(inventoryProvider.notifier).refreshDates();
      });
      expect(container.read(localDayProvider), DateTime(2026, 12, 31));
      now = DateTime(2027, 1, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(container.read(localDayProvider), DateTime(2027, 1, 1));
      expect(refreshed, 1);
      expect(prefs.containsKey(LocalStore.kInventory), isFalse);
      await tester.pump(const Duration(seconds: 1));
      expect(refreshed, 1);
    } finally {
      container.dispose();
    }
  });

  testWidgets('resume skips missed dates and ignores same-day transitions', (
    tester,
  ) async {
    var now = DateTime(2028, 2, 28, 12);
    final container = ProviderContainer(
      overrides: [localClockProvider.overrideWithValue(() => now)],
    );
    final changes = <DateTime>[];
    try {
      container.listen(localDayProvider, (_, day) => changes.add(day));
      for (final day in [28, 29, 29, 32]) {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        now = DateTime(2028, 2, day, 15);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump(Duration.zero);
        expect(container.read(localDayProvider), DateTime(2028, 2, day));
      }
      expect(changes, [DateTime(2028, 2, 29), DateTime(2028, 3, 3)]);
    } finally {
      container.dispose();
    }
  });
}
