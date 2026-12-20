import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/providers/service_providers.dart';
import 'package:pantry_ai/core/repositories/recipe_repository.dart';
import 'package:pantry_ai/core/services/local_store.dart';
import 'package:pantry_ai/features/recipes/recipe_details_screen.dart';
import 'package:pantry_ai/l10n/strings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final scale in [1.0, 1.5]) {
    testWidgets('recipe steps stay below the status bar at $scale text size', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(
            LocalStore(await SharedPreferences.getInstance()),
          ),
        ],
      );
      addTearDown(container.dispose);
      final recipe = container
          .read(kitchenChatMealsProvider(true))
          .singleWhere((r) => r.id == 'local-salmon-rice-bowl');
      tester.view.physicalSize = const Size(360, 656);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                padding: const EdgeInsets.only(top: 44, bottom: 24),
                viewPadding: const EdgeInsets.only(top: 44, bottom: 24),
                textScaler: TextScaler.linear(scale),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: RecipeDetailsScreen(recipe: recipe),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final scroll = find.byType(SingleChildScrollView);
      expect(tester.getTopLeft(scroll).dy, 44);
      final jump = find.text('Jump to method');
      await tester.ensureVisible(jump);
      await tester.pumpAndSettle();
      await tester.tap(jump);
      await tester.pumpAndSettle();
      expect(find.text('Method').hitTestable(), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Method')).dy,
        greaterThanOrEqualTo(44),
      );
      await tester.drag(scroll, const Offset(0, -2400));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(scroll).dy, 44);
      expect(find.text('I cooked this').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
