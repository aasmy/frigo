import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/config/app_config.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/providers/service_providers.dart';
import 'package:pantry_ai/core/repositories/inventory_repository.dart';
import 'package:pantry_ai/core/repositories/shopping_repository.dart';
import 'package:pantry_ai/core/routing/app_router.dart';
import 'package:pantry_ai/core/routing/route_names.dart';
import 'package:pantry_ai/core/services/local_store.dart';
import 'package:pantry_ai/core/theme/app_theme.dart';
import 'package:pantry_ai/l10n/strings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('a checked purchase only enters the kitchen on confirmation', (
    tester,
  ) async {
    final network = AppConfig.networkImagesEnabled;
    AppConfig.networkImagesEnabled = false;
    addTearDown(() => AppConfig.networkImagesEnabled = network);
    SharedPreferences.setMockInitialValues({});
    final store = LocalStore(await SharedPreferences.getInstance());
    final container = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);
    final list = container.read(shoppingListProvider.notifier);
    list.addNeed('Leche', quantity: 1.125, unit: 'L');
    final id = container.read(shoppingListProvider).single.id;
    list.toggleComplete(id);
    appRouter.go(Routes.shoppingList);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: appRouter,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.light(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> review() async {
      await tester.tap(find.byIcon(Icons.more_horiz_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to kitchen'));
      await tester.pumpAndSettle();
    }

    await review();
    appRouter.pop();
    await tester.pumpAndSettle();
    expect(container.read(inventoryProvider), isEmpty);
    await review();
    await tester.tap(find.text('Add to kitchen'));
    await tester.pumpAndSettle();
    final saved = container.read(inventoryProvider).single;
    expect(saved.displayName, 'Leche');
    expect(saved.quantity, 1.125);
    expect(saved.unit, 'L');
    expect(saved.storageLocation, StorageLocation.fridge);
    expect(container.read(shoppingListProvider).single.completed, isTrue);
    expect(appRouter.state.uri.path, Routes.shoppingList);

    // Keep a free-form recipe note visible without converting it into stock.
    list.editNeed(id, 'Milk', measure: '½ cup');
    await tester.pumpAndSettle();
    await review();
    expect(find.textContaining('½ cup'), findsOneWidget);
    expect(find.textContaining('Already have 1.125'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'Carrots');
    await tester.pumpAndSettle();
    expect(find.textContaining('½ cup'), findsNothing);
    expect(find.textContaining('Already have'), findsNothing);
    appRouter.pop();
    await tester.pumpAndSettle();
    expect(container.read(inventoryProvider).single.quantity, 1.125);
  });
}
