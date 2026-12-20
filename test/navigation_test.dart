import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/testing.dart';
import 'package:pantry_ai/core/routing/route_names.dart';
import 'package:pantry_ai/core/services/billing/billing_service.dart';
import 'package:pantry_ai/core/services/frigo_api.dart';
import 'package:pantry_ai/features/settings/settings_screen.dart';
import 'package:pantry_ai/core/repositories/entitlement_repository.dart';
import 'package:pantry_ai/core/providers/service_providers.dart';
import 'package:pantry_ai/core/services/local_store.dart';
import 'package:pantry_ai/core/theme/app_theme.dart';
import 'package:pantry_ai/features/app/scaffold_with_nav.dart';
import 'package:pantry_ai/l10n/strings.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pantry_ai/shared/widgets/route_back_button.dart';

void main() {
  for (final configured in [false, true]) {
    testWidgets(
      configured
          ? 'configured profile keeps the membership route while loading'
          : 'local profile opens receipt scanning and returns to settings',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final store = LocalStore(await SharedPreferences.getInstance());
        final api = configured
            ? FrigoApi(
                Uri.https('example.org'),
                'test',
                MockClient((_) => throw StateError('Unexpected request')),
              )
            : null;
        final router = GoRouter(
          initialLocation: Routes.settings,
          routes: [
            GoRoute(
              path: Routes.settings,
              builder: (_, _) => const SettingsScreen(),
            ),
            GoRoute(
              path: Routes.scan,
              builder: (_, _) => const Scaffold(body: Text('Scanner')),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localStoreProvider.overrideWithValue(store),
              assistantAvailableProvider.overrideWithValue(false),
              billingProvider.overrideWith((_) => BillingService(api, (_) {})),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              theme: AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Free plan'), findsOneWidget);
        expect(
          find.text('See Frigo Pro'),
          configured ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Scan receipt'),
          configured ? findsNothing : findsOneWidget,
        );
        await tester.tap(find.text('Free plan'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        if (configured) {
          expect(find.text('Frigo Pro'), findsOneWidget);
          expect(find.text('Scanner'), findsNothing);
        } else {
          expect(find.text('Scanner'), findsOneWidget);
          router.pop();
          await tester.pumpAndSettle();
          expect(find.text('Unlimited on-device scans'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('large text keeps every small-phone tab legible and reachable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final store = LocalStore(await SharedPreferences.getInstance());
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (_, _, shell) => ScaffoldWithNav(navigationShell: shell),
          branches: [
            for (final path in ['/home', '/kitchen', '/recipes', '/profile'])
              StatefulShellBranch(
                routes: [
                  GoRoute(path: path, builder: (_, _) => const SizedBox()),
                ],
              ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          showAdsProvider.overrideWithValue(false),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final name in [
      'Home',
      'Kitchen',
      'Recipes',
      'Profile',
      'Scan receipt',
    ]) {
      final tab = find.bySemanticsLabel(name);
      expect(tab, findsOneWidget);
      expect(tester.getSize(tab).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(tab).height, greaterThanOrEqualTo(48));
      expect(find.byTooltip(name), findsOneWidget);
      if (name == 'Scan receipt') continue;
      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/${name.toLowerCase()}');
      expect(tester.widget<Text>(find.text(name)).maxLines, 1);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'standalone links exit to the parent and pushed routes return to their caller',
    (tester) async {
      final router = GoRouter(
        initialLocation: '/add',
        routes: [
          GoRoute(
            path: '/add',
            builder: (_, _) =>
                const Scaffold(body: RouteBackButton('/kitchen')),
          ),
          for (final path in ['/kitchen', '/recipes'])
            GoRoute(path: path, builder: (_, _) => const SizedBox()),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(RouteBackButton));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/kitchen');
      expect(router.canPop(), isFalse);

      router.go('/recipes');
      await tester.pumpAndSettle();
      router.push('/add');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(RouteBackButton));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/recipes');
      expect(router.canPop(), isFalse);
    },
  );
}
