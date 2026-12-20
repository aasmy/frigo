import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/receipt_item.dart';
import 'package:pantry_ai/core/models/recipe.dart';
import 'package:pantry_ai/core/providers/service_providers.dart';
import 'package:pantry_ai/core/repositories/preferences_repository.dart';
import 'package:pantry_ai/core/services/images/image_resolver.dart';
import 'package:pantry_ai/core/services/images/ingredient_catalog.dart';
import 'package:pantry_ai/core/services/local_store.dart';
import 'package:pantry_ai/core/theme/app_theme.dart';
import 'package:pantry_ai/features/settings/settings_screen.dart';
import 'package:pantry_ai/l10n/strings.dart';
import 'package:pantry_ai/shared/widgets/food_image.dart';
import 'package:pantry_ai/shared/widgets/recipe_card.dart';
import 'package:pantry_ai/shared/widgets/receipt_item_row.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late final images = ImageResolver.instance;
  late LocalStore store;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = LocalStore(await SharedPreferences.getInstance());
    images.attachStore(store);
  });

  test(
    'opting out invalidates pending picture lookups and survives reopen',
    () async {
      await IngredientCatalog.instance.load();
      expect(images.quick('Chicken Breast'), isNotNull);
      final pending = images.resolve('Chicken Breast');
      await images.setOnline(false);
      expect(await pending, isNull);
      expect(store.readMap(LocalStore.kImageCache), isNull);
      final reopened = LocalStore(await SharedPreferences.getInstance());
      images.attachStore(reopened);
      expect(images.enabled, isFalse);
      expect(images.quick('Chicken Breast'), isNull);
      expect(await images.resolve('Unlisted food'), isNull);
      await images.setOnline(true);
      expect(images.quick('Chicken Breast'), isNotNull);
      expect(reopened.onlinePhotos, isTrue);
    },
  );

  testWidgets('profile can turn off remote photos independently of a reset', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.light(),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final control = find.text('Online food photos');
    await tester.scrollUntilVisible(
      control,
      190,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(control);
    await tester.pumpAndSettle();
    await tester.tap(control);
    await tester.pumpAndSettle();
    expect(store.onlinePhotos, isFalse);
    container.read(preferencesProvider.notifier).reset();
    await tester.pumpAndSettle();
    expect(store.onlinePhotos, isFalse);
    expect(images.enabled, isFalse);
    expect(tester.takeException(), isNull);
  });

  test('restored links cannot send custom names to a remote host', () async {
    await IngredientCatalog.instance.load();
    await store.writeMap(LocalStore.kImageCache, {
      'pickup zzzz': 'https://example.org/private',
      'chicken breast': 'https://example.org/unrelated',
    });
    images.attachStore(LocalStore(await SharedPreferences.getInstance()));
    expect(images.enabled, isTrue);
    expect(images.quick('pickup zzzz'), isNull);
    expect(await images.resolve('pickup zzzz'), isNull);
    final url = IngredientCatalog.instance.imageUrl('Chicken Breast');
    expect(url, isNotNull);
    expect(images.quick('Chicken Breast'), url);
    expect(await images.resolve('zzzz Chicken Breast'), url);
  });

  testWidgets('unconfirmed receipt lines always use local art', (tester) async {
    await IngredientCatalog.instance.load();
    expect(images.quick('Chicken Breast'), isNotNull);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ReceiptItemRow(
            item: const ReceiptItem(
              id: 'test',
              rawName: 'CHK BRST',
              normalizedName: 'Chicken Breast',
              category: FoodCategory.meat,
              quantity: 1,
              unit: 'package',
              isFood: true,
              confidence: 1,
            ),
            onEdit: () {},
            onChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(CachedNetworkImage), findsNothing);
    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stored links cannot bypass the photo setting', (tester) async {
    await images.setOnline(false);
    const link = 'https://example.org/food.webp';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              FoodImage(name: 'Apples', category: FoodCategory.produce),
              RecipePhoto(
                height: 160,
                recipe: Recipe(
                  id: 'local-avocado-egg-toast',
                  title: 'Toast',
                  cookingMinutes: 8,
                  steps: [],
                  ingredients: [],
                  imageUrl: link,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(CachedNetworkImage), findsNothing);
    expect(
      find.descendant(
        of: find.byType(RecipePhoto),
        matching: find.byType(Image),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
