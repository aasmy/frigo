import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/inventory_item.dart';
import '../repositories/inventory_repository.dart';
import 'use_soon_calendar.dart';

/// Three dates per item allow the launcher to refresh without waking the app.
Map<String, Map<String, Object>> kitchenSchedule(List<InventoryItem> items) {
  final days = useSoonCalendar(items);
  return {
    for (final day in days.entries)
      day.key.toIso8601String().split('T').first: {
        'count': day.value.length,
        'names': day.value
            .take(3)
            .map((item) => item.displayName.characters.take(40).toString())
            .join(' · '),
      },
  };
}

final kitchenWidgetProvider = Provider<void>((ref) {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  final inventory = ref.watch(inventoryProvider);
  unawaited(_send(jsonEncode(kitchenSchedule(inventory))));
});

Future<void> _send(String schedule) async {
  try {
    await const MethodChannel(
      'com.frigo.app/kitchen',
    ).invokeMethod<void>('updateWidget', schedule);
  } on PlatformException {
    // The launcher can be unavailable during a system update.
  } on MissingPluginException {
    // No Android host in isolated previews.
  }
}
