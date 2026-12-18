import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import '../motion/motion.dart';

class LoadingReceiptState extends StatelessWidget {
  const LoadingReceiptState({
    super.key,
    required this.message,
    required this.progress,
  });

  final String message;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final saving = progress >= .9;
    return ListView(
      children: [
        ReceiptGuide(progress: progress),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 36, 24, 12),
          child: Semantics(
            liveRegion: true,
            child: Text(
              message,
              style: AppTypography.display(
                MediaQuery.sizeOf(context).width < 360 ? 32 : 38,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            saving
                ? 'Saving your choices and freshness estimates.'
                : 'You’ll review each item before it goes into your kitchen.',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 20),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 6,
            borderRadius: BorderRadius.circular(5),
            backgroundColor: AppColors.surfaceSunken,
            color: AppColors.clay,
          ),
        ),
      ],
    );
  }
}

/// A sample slip framed the same way as the photo we want to capture.
/// The scan line moves only when the reader reports a new stage.
class ReceiptGuide extends StatelessWidget {
  const ReceiptGuide({super.key, this.progress});
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final height = (MediaQuery.sizeOf(context).height * .34).clamp(
      180.0,
      312.0,
    );
    return ExcludeSemantics(
      child: Container(
        height: height,
        decoration: const BoxDecoration(
          color: AppColors.useSoonSoft,
          borderRadius: BorderRadius.only(bottomLeft: Radius.circular(64)),
        ),
        padding: const EdgeInsets.only(bottom: 24),
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: progress ?? .56),
          duration: reduceMotion(context) ? Duration.zero : AppMotion.base,
          curve: AppMotion.enter,
          builder: (_, value, _) => CustomPaint(painter: _Slip(value)),
        ),
      ),
    );
  }
}

class _Slip extends CustomPainter {
  const _Slip(this.position);
  final double position;
  @override
  void paint(Canvas canvas, Size size) {
    final scale = (size.width / 300).clamp(0.0, size.height / 236);
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale);
    final paint = Paint()..color = AppColors.primary;
    final paper = Path()
      ..moveTo(-70, -99)
      ..lineTo(70, -99)
      ..lineTo(70, 99);
    for (int i = 0; i < 14; i++) {
      paper
        ..relativeLineTo(-5, -5)
        ..relativeLineTo(-5, 5);
    }
    paper.close();
    canvas.drawPath(
      paper.shift(const Offset(6, 7)),
      paint..color = AppColors.butter,
    );
    canvas.drawPath(paper, paint..color = AppColors.surface);
    final title = TextPainter(
      text: TextSpan(text: 'Frigo', style: AppTypography.display(25)),
      textDirection: TextDirection.ltr,
    )..layout();
    title.paint(canvas, Offset(-title.width / 2, -86));
    title.dispose();
    void stroke(double x, double y, double width, double height, Color color) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, width, height),
          const Radius.circular(2),
        ),
        paint..color = color,
      );
    }

    for (int x = -54; x < 54; x += 6) {
      stroke(x.toDouble(), -47, 3, 1.5, AppColors.primaryBorder);
      stroke(x.toDouble(), 32, 3, 1.5, AppColors.primaryBorder);
    }
    const lengths = [53.0, 66.0, 39.0, 56.0, 47.0];
    for (int i = 0; i < lengths.length; i++) {
      final y = -36.0 + i * 13;
      stroke(-53, y, lengths[i], 4, AppColors.primaryBorder);
      stroke(32, y, 20, 4, AppColors.textSecondary);
    }
    stroke(-53, 42, 31, 6, AppColors.primary);
    stroke(17, 42, 35, 6, AppColors.primary);
    double x = -37;
    for (final w in [2.0, 4, 1, 2, 1, 3, 5, 1, 1, 4, 3, 2, 2, 1, 4, 2, 1]) {
      canvas.drawRect(
        Rect.fromLTWH(x, 62, w.toDouble(), 15),
        paint..color = AppColors.ink,
      );
      x += w + 2;
    }
    final corner = Path()
      ..moveTo(-101, -82)
      ..lineTo(-101, -104)
      ..quadraticBezierTo(-101, -114, -91, -114)
      ..lineTo(-69, -114);
    paint
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4
      ..color = AppColors.primary;
    for (final dx in [-1.0, 1.0]) {
      for (final dy in [-1.0, 1.0]) {
        canvas.save();
        canvas.scale(dx, dy);
        canvas.drawPath(corner, paint);
        canvas.restore();
      }
    }
    paint.style = PaintingStyle.fill;
    final y = -65 + 134 * position;
    stroke(-116, y - 6, 232, 12, AppColors.clay.withValues(alpha: .12));
    stroke(-116, y - 1.5, 232, 3, AppColors.clay);
  }

  @override
  bool shouldRepaint(_Slip oldDelegate) => position != oldDelegate.position;
}
