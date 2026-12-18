import 'package:flutter/material.dart';

class AppColors {
  const AppColors._();

  static const background = Color(0xFFFAF8F0);
  static const surface = Color(0xFFFFFEF9);
  static const surfaceTint = Color(0xFFF1EFE5);
  static const surfaceSunken = Color(0xFFEAE7DB);
  static const divider = Color(0xFFE1DFD3);
  static const dividerStrong = Color(0xFFC4C4B5);

  static const textPrimary = Color(0xFF202F27);
  static const textSecondary = Color(0xFF505B50);
  static const textTertiary = Color(0xFF60685F);
  static const textInverse = Color(0xFFFFFDF4);

  static const primary = Color(0xFF174D3A);
  static const primaryPressed = Color(0xFF0F362B);
  static const primarySoft = Color(0xFFDFEADB);
  static const primarySofter = Color(0xFFEDF2E6);
  static const primaryBorder = Color(0xFFADBEA6);
  static const onPrimary = Color(0xFFFFFDF4);

  static const ink = Color(0xFF182F27);
  static const onInk = Color(0xFFFFFBEA);
  static const clay = Color(0xFFA34227);
  static const apricot = Color(0xFFF9C39B);
  static const butter = Color(0xFFF6DEA0);

  static const fresh = Color(0xFF295C39);
  static const freshSoft = Color(0xFFDFEDD1);
  static const useSoon = Color(0xFF7F480C);
  static const useSoonSoft = Color(0xFFFBE7BB);
  static const expired = Color(0xFF993A28);
  static const expiredSoft = Color(0xFFF9DED3);
  static const frozen = Color(0xFF2E536B);
  static const frozenSoft = Color(0xFFDCEAF0);
  static const freezer = frozen;
  static const freezerSoft = frozenSoft;
  static const unknown = textSecondary;
  static const unknownSoft = surfaceTint;

  static const scrim = Color(0x7316231B);
  static const cardShadow = [
    BoxShadow(color: Color(0x092D2A18), blurRadius: 8, offset: Offset(0, 3)),
  ];
  static const floatingShadow = [
    BoxShadow(color: Color(0x24232D20), blurRadius: 18, offset: Offset(0, 6)),
  ];
}
