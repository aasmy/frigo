import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final localClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Recheck the calendar on resume, including after travel or a suspended timer.
/// A same-day resume reschedules midnight without notifying date listeners.
final localDayProvider = Provider.autoDispose<DateTime>((ref) {
  final now = ref.watch(localClockProvider)();
  final midnight = DateTime(now.year, now.month, now.day + 1);
  final timer = Timer(midnight.difference(now), ref.invalidateSelf);
  final lifecycle = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  ref.onDispose(lifecycle.dispose);
  return DateTime(now.year, now.month, now.day);
});
