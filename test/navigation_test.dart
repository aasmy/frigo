import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pantry_ai/shared/widgets/route_back_button.dart';

void main() {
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
