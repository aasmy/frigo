import 'package:flutter/material.dart';

/// Move the picture beside the caption when the main heading needs the
/// full width to keep its words intact.
class ItemHeading extends StatelessWidget {
  const ItemHeading({
    super.key,
    required this.caption,
    required this.title,
    required this.style,
    required this.image,
    required this.imageSize,
  });

  final Widget caption;
  final String title;
  final TextStyle style;
  final Widget Function(double size) image;
  final double imageSize;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final available = constraints.maxWidth - imageSize - 8;
      final measure = TextPainter(
        text: TextSpan(text: title, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.localeOf(context),
        maxLines: 2,
      )..layout(maxWidth: available.clamp(0.0, double.infinity));
      final stacked =
          measure.didExceedMaxLines || measure.minIntrinsicWidth > available;
      measure.dispose();

      final heading = Text(title, style: style);
      if (stacked) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: caption),
                const SizedBox(width: 8),
                image(56),
              ],
            ),
            const SizedBox(height: 6),
            heading,
          ],
        );
      }
      return Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [caption, const SizedBox(height: 8), heading],
            ),
          ),
          const SizedBox(width: 8),
          image(imageSize),
        ],
      );
    },
  );
}
