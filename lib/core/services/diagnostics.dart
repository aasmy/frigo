import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../config/app_config.dart';
import 'frigo_api.dart';

/// Best-effort reports for the root isolate. No exception text or raw stacks.
class Diagnostics {
  Diagnostics(this._api, {required this.build, required this.platform});

  final FrigoApi _api;
  final int build;
  final String platform;
  final _seen = <String>{};
  static final _location = RegExp(
    r'^\s*#\d+\s+.*\(package:pantry_ai/((?:[a-z0-9_]+/){0,6}[a-z0-9_]+\.dart:\d{1,7})(?::\d+)?\)\s*$',
    multiLine: true,
  );

  static void install() {
    const enabled = bool.fromEnvironment('FRIGO_DIAGNOSTICS');
    const build = int.fromEnvironment('FRIGO_BUILD');
    final origin = FrigoApi.parseOrigin(AppConfig.apiOrigin);
    if (!enabled || !kReleaseMode || kIsWeb || build <= 0 || origin == null) {
      return;
    }
    final platform = switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      _ => null,
    };
    if (platform == null) return;

    // Use an ephemeral rate-limit key. No persistent installation ID is sent.
    final sink = Diagnostics(
      FrigoApi(origin, const Uuid().v4(), http.Client()),
      build: build,
      platform: platform,
    );
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      unawaited(
        sink.capture(details.exception, details.stack, framework: true),
      );
      previous?.call(details);
    };
    final dispatcher = PlatformDispatcher.instance;
    final priorUnhandled = dispatcher.onError;
    dispatcher.onError = (error, stack) {
      unawaited(sink.capture(error, stack));
      return priorUnhandled?.call(error, stack) ?? false;
    };
  }

  Future<void> capture(
    Object error,
    StackTrace? stack, {
    bool framework = false,
  }) async {
    try {
      if (_seen.length >= 5) return;
      final category = switch (error) {
        RangeError() => 'range',
        ArgumentError() => 'argument',
        TypeError() => 'type',
        FormatException() => 'format',
        StateError() => 'state',
        FlutterError() => 'framework',
        TimeoutException() => 'timeout',
        _ => 'other',
      };
      final frames = _location
          .allMatches(stack?.toString() ?? '')
          .map((match) => match.group(1)!)
          .where((frame) => frame.length <= 140)
          .take(5)
          .toList();
      final source = framework ? 'framework' : 'unhandled';
      if (!_seen.add('$source/$category/$frames')) return;
      await _api.post('/v1/diagnostics', {
        'platform': platform,
        'build': build,
        'source': source,
        'category': category,
        'frames': frames,
      }, timeout: const Duration(seconds: 4));
    } catch (_) {
      // A broken reporter must never trigger the uncaught error hook again.
    }
  }
}
