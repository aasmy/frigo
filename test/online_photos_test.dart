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
import 'package:pantry_ai/core/services/images/recipe_photo_url.dart';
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
    'a saved catalog match does not opt a kitchen into online photos',
    () async {
      await IngredientCatalog.instance.load();
      const name = 'chicken breast';
      final link = IngredientCatalog.instance.imageUrl(name);
      expect(link, isNotNull);
      await store.writeMap(LocalStore.kImageCache, {name: link});
      final reopened = LocalStore(await SharedPreferences.getInstance());
      images.attachStore(reopened);
      expect(reopened.onlinePhotos, isFalse);
      expect(images.quick(name), isNull);
      expect(await images.resolve(name), isNull);
      await images.setOnline(true);
      images.attachStore(LocalStore(await SharedPreferences.getInstance()));
      expect(images.enabled, isTrue);
      expect(images.quick(name), link);
    },
  );

  test(
    'opting out invalidates pending picture lookups and survives reopen',
    () async {
      await images.setOnline(true);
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

  testWidgets('profile opts into photos and keeps an opt-out across reset', (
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
    expect(store.onlinePhotos, isFalse);
    expect(images.enabled, isFalse);
    await tester.tap(control);
    await tester.pumpAndSettle();
    expect(store.onlinePhotos, isTrue);
    expect(images.enabled, isTrue);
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
    await images.setOnline(true);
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
    await images.setOnline(true);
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

  test('only direct library thumbnails qualify for recipe photos', () {
    const base = 'https://www.themealdb.com/images/media/meals/';
    const link = '${base}beef_01-A.jpg';
    expect(recipePhotoUrl(link), link);
    const bare = 'https://themealdb.com/images/media/meals/pie.webp';
    expect(recipePhotoUrl(bare), bare);
    for (final value in [
      null,
      55,
      '',
      base,
      '$link?user=private',
      '$link#extra',
      '$link/preview',
      '$base../other.jpg',
      '${base}folder%2Fother.jpg',
      link.replaceFirst('https:', 'http:'),
      link.replaceFirst('www.', 'user@www.'),
      link.replaceFirst('.com', '.com:443'),
      link.replaceFirst('.com', '.com.example.org'),
    ]) {
      expect(recipePhotoUrl(value), isNull, reason: '$value');
    }
  });

  testWidgets(
    'old links and changed local covers stay illustrated when online',
    (tester) async {
      await images.setOnline(true);
      expect(images.enabled, isTrue);
      for (final (id, link) in [
        ('meal-123', 'https://example.org/old.jpg'),
        (
          'meal-456',
          'https://www.themealdb.com/images/media/meals/pie.jpg?extra=1',
        ),
        (
          'local-avocado-egg-toast',
          'https://www.themealdb.com/images/media/meals/pie.jpg',
        ),
      ]) {
        final saved = Recipe.fromJson({
          'id': id,
          'title': 'Saved recipe',
          'image_url': link,
        });
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: RecipePhoto(height: 160, recipe: saved)),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(CachedNetworkImage), findsNothing);
        expect(find.byType(Image), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('stored links stay offline before the first opt-in', (
    tester,
  ) async {
    expect(images.enabled, isFalse);
    const link = 'https://www.themealdb.com/images/media/meals/food.webp';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              FoodImage(name: 'Apples', category: FoodCategory.produce),
              RecipePhoto(
                height: 160,
                recipe: Recipe(
                  id: 'meal-123',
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
