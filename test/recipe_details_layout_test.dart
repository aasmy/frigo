import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/inventory_item.dart';
import 'package:pantry_ai/core/providers/service_providers.dart';
import 'package:pantry_ai/core/repositories/inventory_repository.dart';
import 'package:pantry_ai/core/repositories/recipe_repository.dart';
import 'package:pantry_ai/core/repositories/shopping_repository.dart';
import 'package:pantry_ai/core/services/local_store.dart';
import 'package:pantry_ai/features/recipes/recipe_details_screen.dart';
import 'package:pantry_ai/l10n/strings.dart';
import 'package:pantry_ai/shared/widgets/ingredient_status_row.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('open recipe follows incoming and used groceries', (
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
    final kitchen = container.read(inventoryProvider.notifier);
    final now = DateTime.now();
    InventoryItem lot(String name, {DateTime? date, bool known = true}) =>
        InventoryItem(
          id: name,
          name: name,
          category: FoodCategory.values.first,
          quantity: 1,
          quantityKnown: known,
          unit: 'piece',
          storageLocation: StorageLocation.fridge,
          purchaseDate: now,
          packageDate: date,
          imageUrl: 'local',
        );
    kitchen.addItem(lot('Rice'));
    final recipe = container
        .read(kitchenChatMealsProvider(true))
        .singleWhere((r) => r.id == 'local-salmon-rice-bowl');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RecipeDetailsScreen(recipe: recipe),
        ),
      ),
    );
    await tester.pumpAndSettle();
    IngredientStatusRow row(String name) => tester
        .widgetList<IngredientStatusRow>(find.byType(IngredientStatusRow))
        .singleWhere((row) => row.ingredient.name == name);
    expect(row('Rice').ingredient.available, isTrue);
    expect(row('Salmon').add, isNotNull);
    kitchen.removeItem('Rice');
    kitchen.addItem(lot('Salmon', date: now));
    kitchen.addItem(lot('Spinach', known: false));
    kitchen.addItem(lot('Lime', date: now.subtract(const Duration(days: 3))));
    await tester.pumpAndSettle();
    expect(row('Rice').ingredient.available, isFalse);
    expect(row('Salmon').ingredient.useSoon, isTrue);
    expect(row('Salmon').add, isNull);
    expect(row('Spinach').ingredient.available, isTrue);
    expect(row('Spinach').ingredient.quantityLabel, isNull);
    expect(row('Lime').ingredient.available, isFalse);
    expect(container.read(shoppingListProvider), isEmpty);
    row('Rice').add!();
    await tester.pumpAndSettle();
    expect(row('Rice').add, isNull);
    expect(container.read(shoppingListProvider).single.name, 'Rice');
    expect(tester.takeException(), isNull);
  });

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
