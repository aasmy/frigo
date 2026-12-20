import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/repositories/entitlement_repository.dart';
import '../../core/repositories/inventory_repository.dart';
import '../../shared/widgets/frigo_banner_ad.dart';

import '../../l10n/strings.dart';
import '../../core/routing/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../shared/motion/motion.dart';
import '../../core/utils/haptics.dart';

class ScaffoldWithNav extends ConsumerWidget {
  const ScaffoldWithNav({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  void _goBranch(int index) {
    Haptics.tap();
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = navigationShell.currentIndex;
    final compact =
        MediaQuery.sizeOf(context).width <
        MediaQuery.textScalerOf(context).scale(12) * 23;
    // Keep the first scan and manual entry targets in place. A late banner
    // can otherwise appear under a finger reaching for either action.
    final firstShop =
        current == _Tab.home.branch &&
        ref.watch(inventoryProvider.select((items) => items.isEmpty));
    final showAds = !firstShop && ref.watch(showAdsProvider);
    return Scaffold(
      body: navigationShell,
      // One banner for the whole shell, pinned above the nav bar. The scan,
      // confirm and cook flows are full-screen routes *above* this shell, so
      // they are ad-free without needing a rule anywhere else.
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showAds) const FrigoBannerAd(),
          Material(
            color: AppColors.surface,
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Divider(),
                  Row(
                    children: [
                      for (final tab in _Tab.values)
                        Expanded(
                          flex: compact ? tab.compactFlex : 10,
                          child: _Destination(
                            tab: tab,
                            active: tab.branch == current,
                            onTap: () {
                              if (tab == _Tab.scan) {
                                Haptics.light();
                                context.push(Routes.scan);
                              } else {
                                _goBranch(tab.branch);
                              }
                            },
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _Tab {
  home(0),
  kitchen(1),
  scan(-1),
  recipes(2),
  profile(3);

  const _Tab(this.branch);

  // Shift equal space from both ends so the scan button stays centered.
  int get compactFlex => switch (this) {
    home || profile => 9,
    kitchen || recipes => 11,
    scan => 10,
  };

  String label(AppLocalizations strings) => switch (this) {
    home => strings.home,
    kitchen => strings.kitchen,
    scan => strings.scanReceipt,
    recipes => strings.recipes,
    profile => strings.profile,
  };
  final int branch;
}

class _Destination extends StatelessWidget {
  const _Destination({
    required this.tab,
    required this.active,
    required this.onTap,
  });
  final _Tab tab;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = tab.label(context.strings);
    final scan = tab == _Tab.scan;
    final color = scan
        ? AppColors.onPrimary
        : active
        ? AppColors.primary
        : AppColors.textSecondary;
    final icon = CustomPaint(
      size: Size.square(scan ? 29 : 24),
      painter: _TabSymbol(tab, color, active),
    );
    return Semantics(
      button: true,
      selected: active,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: PressableScale(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 76),
            child: Center(
              child: scan
                  ? DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.clay,
                        borderRadius: BorderRadius.circular(19),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(13),
                        child: icon,
                      ),
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          icon,
                          const SizedBox(height: 5),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                label,
                                maxLines: 1,
                                softWrap: false,
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: color,
                                      fontWeight: active
                                          ? FontWeight.w800
                                          : FontWeight.w500,
                                    ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TabSymbol extends CustomPainter {
  const _TabSymbol(this.tab, this.color, this.active);
  final _Tab tab;
  final Color color;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = active ? 2 : 1.65;
    void shape(Path path) {
      if (active) canvas.drawPath(path, Paint()..color = AppColors.primarySoft);
      canvas.drawPath(path, pen);
    }

    switch (tab) {
      case _Tab.home:
        shape(
          Path()
            ..moveTo(3, 10)
            ..lineTo(10, 3)
            ..quadraticBezierTo(12, 1, 14, 3)
            ..lineTo(21, 10)
            ..lineTo(21, 18)
            ..quadraticBezierTo(21, 21, 18, 21)
            ..lineTo(6, 21)
            ..quadraticBezierTo(3, 21, 3, 18)
            ..close(),
        );
        canvas.drawPath(
          Path()
            ..moveTo(10, 21)
            ..lineTo(10, 16)
            ..arcToPoint(const Offset(14, 16), radius: const Radius.circular(2))
            ..lineTo(14, 21),
          pen,
        );
      case _Tab.kitchen:
        shape(
          Path()..addRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTRB(5, 2, 19, 22),
              const Radius.circular(3),
            ),
          ),
        );
        canvas.drawPath(
          Path()
            ..moveTo(5, 10)
            ..lineTo(19, 10)
            ..moveTo(9, 6)
            ..lineTo(9, 7)
            ..moveTo(9, 13.5)
            ..lineTo(9, 16.5),
          pen,
        );
      case _Tab.scan:
        for (var i = 0; i < 4; i++) {
          canvas.drawPath(
            Path()
              ..moveTo(2, 7)
              ..lineTo(2, 4)
              ..quadraticBezierTo(2, 2, 4, 2)
              ..lineTo(7, 2),
            pen,
          );
          canvas.translate(24, 0);
          canvas.rotate(1.57079632679);
        }
        canvas.drawPath(
          Path()
            ..moveTo(7, 17.5)
            ..lineTo(7, 6.5)
            ..lineTo(17, 6.5)
            ..lineTo(17, 17.5)
            ..lineTo(14.5, 16)
            ..lineTo(12, 17.5)
            ..lineTo(9.5, 16)
            ..close()
            ..moveTo(10, 10)
            ..lineTo(14, 10)
            ..moveTo(10, 13)
            ..lineTo(12, 13),
          pen,
        );
      case _Tab.recipes:
        shape(
          Path()
            ..moveTo(4, 16)
            ..quadraticBezierTo(4, 6, 12, 6)
            ..quadraticBezierTo(20, 6, 20, 16)
            ..close(),
        );
        canvas.drawPath(
          Path()
            ..moveTo(2, 16)
            ..lineTo(22, 16)
            ..moveTo(5, 20)
            ..lineTo(19, 20)
            ..moveTo(12, 6)
            ..lineTo(12, 3)
            ..moveTo(10.5, 3)
            ..lineTo(13.5, 3)
            ..moveTo(8, 12)
            ..quadraticBezierTo(8.5, 10, 10, 10),
          pen,
        );
      case _Tab.profile:
        shape(Path()..addOval(const Rect.fromLTWH(8, 2, 8, 8)));
        shape(
          Path()
            ..moveTo(4, 20)
            ..quadraticBezierTo(4, 13.5, 12, 13.5)
            ..quadraticBezierTo(20, 13.5, 20, 20)
            ..quadraticBezierTo(12, 22, 4, 20)
            ..close(),
        );
    }
  }

  @override
  bool shouldRepaint(_TabSymbol oldDelegate) =>
      tab != oldDelegate.tab ||
      active != oldDelegate.active ||
      color != oldDelegate.color;
}
