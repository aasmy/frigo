import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';

class FrigoLogo extends StatelessWidget {
  const FrigoLogo({super.key, this.size = 88});
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: const _FridgeMark());
}

class _FridgeMark extends CustomPainter {
  const _FridgeMark();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 40);
    final paint = Paint()..color = AppColors.primary;
    canvas.drawPath(
      Path()
        ..moveTo(20, 10)
        ..quadraticBezierTo(11, 10, 10, 2)
        ..quadraticBezierTo(19, 1, 20, 10)
        ..moveTo(21, 10)
        ..quadraticBezierTo(21, 1, 33, 0)
        ..quadraticBezierTo(32, 10, 21, 10),
      paint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(6, 11, 34, 39),
        const Radius.circular(7),
      ),
      paint,
    );
    paint
      ..color = AppColors.onPrimary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.1
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(6, 22), const Offset(34, 22), paint);
    canvas.drawLine(const Offset(13, 16.5), const Offset(13, 18), paint);
    canvas.drawLine(const Offset(13, 26.5), const Offset(13, 31), paint);
  }

  @override
  bool shouldRepaint(_FridgeMark oldDelegate) => false;
}

class FrigoWordmark extends StatelessWidget {
  const FrigoWordmark({super.key, this.markSize = 36});

  final double markSize;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      FrigoLogo(size: markSize),
      SizedBox(width: markSize * .12),
      Flexible(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            'Frigo',
            style: AppTypography.display(
              markSize * .95,
              color: AppColors.primary,
            ).copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ),
    ],
  );
}
