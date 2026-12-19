import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/repositories/entitlement_repository.dart';
import 'core/routing/app_router.dart';
import 'core/services/kitchen_widget.dart';
import 'core/services/notifications/notification_scheduler.dart';
import 'core/theme/app_theme.dart';

class FrigoApp extends ConsumerWidget {
  const FrigoApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Subscribe before the first screen so pending store updates are delivered.
    ref.read(billingProvider);
    ref.watch(kitchenWidgetProvider);
    return MaterialApp.router(
      title: 'Frigo',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      scrollBehavior: const _SmoothScroll(),
      routerConfig: appRouter,
      builder: (context, child) =>
          NotificationSync(child: child ?? const SizedBox.shrink()),
    );
  }
}

/// Gentle overscroll on every platform + no stretch/glow, for a quieter feel.
class _SmoothScroll extends MaterialScrollBehavior {
  const _SmoothScroll();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}
