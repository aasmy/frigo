import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/services/ai/recipe_templates.dart';
import 'package:pantry_ai/shared/motion/motion.dart';
import 'package:pantry_ai/shared/widgets/frigo_illustration.dart';

void main() {
  group('illustrations', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    test('each local recipe has its own cover at all three densities', () async {
      final ids = kRecipeTemplates.map((t) => t.id).toSet();
      expect(ids.length, kRecipeTemplates.length);
      for (final id in ids) {
        for (final scale in [1.0, 2.0, 3.0]) {
          final config = ImageConfiguration(devicePixelRatio: scale);
          final key = await AssetImage('assets/illustrations/$id.webp').obtainKey(config);
          expect(key.scale, scale, reason: id);
          expect((await rootBundle.load(key.name)).lengthInBytes, greaterThan(0));
        }
      }
    });

    for (final scale in [1.0, 2.0, 3.0]) {
      test('every scene decodes at ${scale}x with its intended crop', () async {
        final config = ImageConfiguration(devicePixelRatio: scale);
        for (final art in FrigoArt.values) {
          final key = await AssetImage(art.path).obtainKey(config);
          expect(key.scale, scale, reason: art.path);
          final bytes = await rootBundle.load(key.name);
          final codec = await ui.instantiateImageCodec(bytes.buffer.asUint8List(
            bytes.offsetInBytes,
            bytes.lengthInBytes,
          ));
          final image = (await codec.getNextFrame()).image;
          expect(image.width, 400 * scale, reason: key.name);
          expect(image.width / image.height, art.aspectRatio, reason: key.name);
          image.dispose();
          codec.dispose();
        }
      });
    }
  });

  group('reduce motion', () {
    /// Builds [child] with the platform's "disable animations" flag set, the
    /// way an accessibility setting would.
    Widget reduced(Widget child) => MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Directionality(textDirection: TextDirection.ltr, child: child),
        );

    testWidgets('FadeSlideIn renders its child immediately, fully opaque',
        (tester) async {
      await tester.pumpWidget(reduced(
        const FadeSlideIn(index: 5, child: Text('hello')),
      ));

      // No pump past the first frame: with motion reduced there is no
      // entrance to wait through, so a staggered row must not start invisible.
      expect(find.text('hello'), findsOneWidget);
      expect(find.byType(Opacity), findsNothing);
      expect(find.byType(Transform), findsNothing);
    });

    testWidgets('AnimatedCounter shows the final value, not a tween',
        (tester) async {
      await tester.pumpWidget(reduced(const AnimatedCounter(42, suffix: ' x')));
      expect(find.text('42 x'), findsOneWidget);
    });

    testWidgets('AnimatedCounter does count up when motion is allowed',
        (tester) async {
      await tester.pumpWidget(const Directionality(
        textDirection: TextDirection.ltr,
        child: AnimatedCounter(42),
      ));
      await tester.pump();
      expect(find.text('42'), findsNothing, reason: 'should start below 42');
      await tester.pumpAndSettle();
      expect(find.text('42'), findsOneWidget);
    });
  });

  test('ingredient catalog is still valid JSON with every name verified', () {
    final raw = File('assets/data/ingredients.json').readAsStringSync();
    final names = (jsonDecode(raw) as List).cast<String>();
    expect(names.length, greaterThan(800));
    expect(names.toSet().length, names.length, reason: 'duplicate entries');
    expect(names.every((n) => n.trim() == n && n.isNotEmpty), isTrue);
  });
}
