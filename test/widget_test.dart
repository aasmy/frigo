import 'package:pantry_ai/core/config/app_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pantry_ai/core/providers/service_providers.dart';
import 'package:pantry_ai/core/repositories/inventory_repository.dart';
import 'package:pantry_ai/core/services/local_store.dart';
import 'package:pantry_ai/core/services/images/image_resolver.dart';
import 'package:pantry_ai/core/services/images/ingredient_catalog.dart';
import 'package:pantry_ai/core/repositories/shopping_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    AppConfig.networkImagesEnabled = false;
  });
  test('new kitchens and shopping lists stay empty until filled', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(LocalStore(prefs))],
    );
    addTearDown(container.dispose);

    expect(container.read(shoppingListProvider), isEmpty);
    expect(container.read(inventoryProvider), isEmpty);
    await Future<void>.delayed(Duration.zero);
    expect(prefs.containsKey(LocalStore.kInventory), isFalse);
    expect(prefs.containsKey(LocalStore.kShopping), isFalse);
  });

  test('clearing a sample kitchen stays empty after reopening', () async {
    SharedPreferences.setMockInitialValues({});
    final store = LocalStore(await SharedPreferences.getInstance());
    ProviderContainer open() => ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    final initial = open();
    addTearDown(initial.dispose);
    initial.read(inventoryProvider.notifier).resetToDemo();
    final saved = open();
    addTearDown(saved.dispose);
    expect(saved.read(inventoryProvider), isNotEmpty);
    await saved.read(inventoryProvider.notifier).clear();
    final cleared = open();
    addTearDown(cleared.dispose);
    expect(cleared.read(inventoryProvider), isEmpty);
  });

  test('clearing a kitchen forgets old and pending picture lookups', () async {
    SharedPreferences.setMockInitialValues({});
    final store = LocalStore(await SharedPreferences.getInstance());
    final kitchen = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    addTearDown(kitchen.dispose);
    await store.writeMap(LocalStore.kImageCache, {'old name': 'cached'});
    await store.writeMap(LocalStore.kPreferences, {'keep': true});
    await IngredientCatalog.instance.load();
    final images = ImageResolver.instance..attachStore(store);
    await images.setOnline(true);
    AppConfig.networkImagesEnabled = true;
    addTearDown(() => AppConfig.networkImagesEnabled = false);
    expect(images.quick('old name'), isNull);
    final pending = images.resolve('Chicken Breast');
    final cleared = kitchen.read(inventoryProvider.notifier).clear();
    expect(await pending, isNull);
    await cleared;
    expect(images.quick('old name'), isNull);
    expect(store.readMap(LocalStore.kImageCache), isNull);
    expect(store.readMap(LocalStore.kPreferences), {'keep': true});
    expect(await images.resolve('Chicken Breast'), isNotNull);
    expect(store.readMap(LocalStore.kImageCache)!.keys, ['chicken breast']);
  });

  testWidgets('MaterialApp builds', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [localStoreProvider.overrideWithValue(LocalStore(prefs))],
        child: const MaterialApp(home: Scaffold(body: Text('ok'))),
      ),
    );
    expect(find.text('ok'), findsOneWidget);
  });
}
