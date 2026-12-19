import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/repositories/entitlement_repository.dart';
import 'core/repositories/inventory_repository.dart';
import 'core/routing/app_router.dart';
import 'core/services/local_day.dart';
import 'core/services/kitchen_widget.dart';
import 'core/services/notifications/notification_scheduler.dart';
import 'core/theme/app_theme.dart';
import 'l10n/strings.dart';

class FrigoApp extends ConsumerWidget {
  const FrigoApp({super.key, this.locale});

  final Locale? locale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Subscribe before the first screen so pending store updates are delivered.
    ref.read(billingProvider);
    ref.watch(kitchenWidgetProvider);
    ref.listen(localDayProvider, (_, day) {
      ref.read(inventoryProvider.notifier).refreshDates();
      ref
          .read(entitlementProvider.notifier)
          .refreshPeriod(ref.read(localClockProvider)());
    });
    return MaterialApp.router(
      title: 'Frigo',
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      scrollBehavior: const _SmoothScroll(),
      routerConfig: appRouter,
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: NotificationSync(child: child ?? const SizedBox.shrink()),
      ),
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
