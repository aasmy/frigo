import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../config/app_config.dart';
import 'frigo_api.dart';

enum ScanOutcome {
  quota,
  cancelled,
  pickerError,
  unreadable,
  readError,
  interrupted,
  discarded,
  retried,
  saved,
}

enum ScanReader { none, local, hosted, fallback }

typedef ScanMetric = ({
  bool camera,
  ScanOutcome outcome,
  ScanReader reader,
  bool edited,
});

typedef ScanReporter = void Function(ScanMetric);

/// Each real attempt produces at most one summary. No receipt fields or IDs.
final scanReporterProvider = Provider<ScanReporter>((ref) {
  const enabled = bool.fromEnvironment('FRIGO_SCAN_METRICS');
  const build = int.fromEnvironment('FRIGO_BUILD');
  final origin = FrigoApi.parseOrigin(AppConfig.apiOrigin);
  if (!enabled ||
      !kReleaseMode ||
      kIsWeb ||
      build <= 0 ||
      origin == null ||
      ![
        TargetPlatform.android,
        TargetPlatform.iOS,
      ].contains(defaultTargetPlatform)) {
    return (_) {};
  }
  final client = http.Client();
  ref.onDispose(client.close);
  final api = FrigoApi(origin, const Uuid().v4(), client);
  return (metric) =>
      unawaited(sendScanMetric(api, metric, build, defaultTargetPlatform.name));
});

Future<void> sendScanMetric(
  FrigoApi api,
  ScanMetric metric,
  int build,
  String platform,
) async {
  try {
    await api.post('/v1/scan-metrics', {
      'platform': platform,
      'build': build,
      'source': metric.camera ? 'camera' : 'gallery',
      'outcome': metric.outcome.name,
      'reader': metric.reader.name,
      'edited': metric.edited,
    }, timeout: const Duration(seconds: 4));
  } catch (_) {
    // Offline scans never queue or retry reports.
  }
}
