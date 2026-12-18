import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pantry_ai/core/services/diagnostics.dart';
import 'package:pantry_ai/core/services/frigo_api.dart';

void main() {
  late List<dynamic> reports;
  late Diagnostics reporter;
  setUp(() {
    reports = [];
    reporter = Diagnostics(
      FrigoApi(
        Uri.parse('https://example.org'),
        'session',
        MockClient((r) async {
          reports.add(jsonDecode(r.body));
          return http.Response('{}', 503);
        }),
      ),
      platform: 'android',
      build: 42,
    );
  });

  test('only package file names and positions survive redaction', () async {
    final stack = StackTrace.fromString(
      '''#0      secret (file:///users/name/photo.jpg:27:3)
#1      name (package:pantry_ai/features/scan/scan_screen.dart:35:4)
#2      other (package:other/thing.dart:44:7)
#3      name (package:pantry_ai/../../user.dart:1:4)
#4      hello (package:pantry_ai/main.dart:12:7)
''',
    );
    await reporter.capture(StateError('receipt and purchase token'), stack);
    expect(reports.single, {
      'platform': 'android',
      'build': 42,
      'source': 'unhandled',
      'category': 'state',
      'frames': ['features/scan/scan_screen.dart:35', 'main.dart:12'],
    });
  });
  test(
    'offline failures never recurse, duplicates and error storms are capped',
    () async {
      for (var i = 0; i < 16; i++) {
        final stack = StackTrace.fromString(
          '#0      action (package:pantry_ai/main.dart:$i:9)',
        );
        await reporter.capture(
          const FormatException('private'),
          stack,
          framework: true,
        );
        await reporter.capture(
          const FormatException('other'),
          stack,
          framework: true,
        );
      }
      expect(reports, hasLength(5));
      expect(reports.last['frames'], ['main.dart:4']);
      expect(reports.first['source'], 'framework');
    },
  );
}
