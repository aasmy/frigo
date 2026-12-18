import 'package:flutter/material.dart';

import 'app_colors.dart';

class AppTypography {
  const AppTypography._();

  static TextStyle display(double size, {Color color = AppColors.ink}) =>
      TextStyle(
        fontFamily: 'Fraunces',
        fontSize: size,
        fontWeight: FontWeight.w600,
        fontVariations: const [
          FontVariation('SOFT', 45),
          FontVariation('opsz', 52),
        ],
        letterSpacing: -size * .038,
        height: 1.06,
        color: color,
      );

  static const caption = TextStyle(
    fontFamily: 'DM Sans',
    fontSize: 11.5,
    fontWeight: FontWeight.w700,
    height: 1.35,
    letterSpacing: 1.25,
    color: AppColors.textSecondary,
  );

  static TextTheme build() {
    TextStyle sans(
      double size,
      FontWeight weight,
      double height, {
      double spacing = 0,
      Color color = AppColors.textPrimary,
    }) => TextStyle(
      fontFamily: 'DM Sans',
      fontSize: size,
      fontWeight: weight,
      height: height,
      letterSpacing: spacing,
      color: color,
    );

    return TextTheme(
      displayLarge: display(60),
      displayMedium: display(50),
      displaySmall: display(41),
      headlineLarge: display(34),
      headlineMedium: display(28),
      headlineSmall: display(24),
      titleLarge: sans(21, FontWeight.w700, 1.22, spacing: -.6),
      titleMedium: sans(17, FontWeight.w700, 1.3, spacing: -.3),
      titleSmall: sans(15, FontWeight.w700, 1.3, spacing: -.15),
      bodyLarge: sans(17, FontWeight.w400, 1.45),
      bodyMedium: sans(15, FontWeight.w400, 1.45),
      bodySmall: sans(
        13.5,
        FontWeight.w400,
        1.4,
        color: AppColors.textSecondary,
      ),
      labelLarge: sans(15.5, FontWeight.w700, 1.2),
      labelMedium: sans(
        13,
        FontWeight.w500,
        1.35,
        color: AppColors.textSecondary,
      ),
      labelSmall: sans(12, FontWeight.w600, 1.3, color: AppColors.textTertiary),
    );
  }
}
