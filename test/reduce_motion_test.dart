import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/shared/motion/motion.dart';
import 'package:pantry_ai/shared/motion/success_check.dart';
import 'package:pantry_ai/shared/widgets/skeleton.dart';

void main() {
  testWidgets(
    'changing motion preferences stops ongoing work and cancels delayed entrances',
    (tester) async {
      Widget scene(bool still) => MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: const Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: [
              Skeleton(height: 16),
              SuccessCheck(),
              FadeSlideIn(index: 8, child: Text('Ready')),
              AnimatedCounter(12),
            ],
          ),
        ),
      );
      await tester.pumpWidget(scene(false));
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpWidget(scene(true));
      await tester.pump();
      expect(find.text('12'), findsOneWidget);
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pumpWidget(scene(false));
      expect(tester.binding.hasScheduledFrame, isTrue);
    },
  );
}
