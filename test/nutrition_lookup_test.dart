import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/inventory_item.dart';
import 'package:pantry_ai/core/repositories/inventory_repository.dart';
import 'package:pantry_ai/core/services/nutrition.dart';
import 'package:pantry_ai/features/assistant/kitchen_answers.dart';
import 'package:pantry_ai/features/assistant/nutrition_lookup.dart';
import 'package:pantry_ai/l10n/strings.dart';

class _Kitchen extends InventoryNotifier {
  _Kitchen(this.items);
  final List<InventoryItem> items;

  @override
  List<InventoryItem> build() => items;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Nutrition reference;
  setUpAll(() async => reference = await Nutrition.load());

  Future<void> open(
    WidgetTester tester, [
    List<InventoryItem> items = const [],
  ]) async {
    tester.view.physicalSize = const Size(350, 670);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          nutritionProvider.overrideWith((_) => reference),
          inventoryProvider.overrideWith(() => _Kitchen(items)),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showKitchenAnswer(context, KitchenQuestion.nutrition),
                child: Text(context.strings.checkNutrition),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Check nutrition'));
    await tester.pumpAndSettle();
    expect(find.byType(NutritionLookup), findsOneWidget);
  }

  test('kitchen matches preserve all raw references exactly once', () {
    final matches = reference.rawMatches([
      'fresh spinach',
      'Baby Spinach',
      'raw apple',
      'peeled apple',
      'fried apple',
      'Rice milk',
      'Mango chutney',
      'roasted carrots',
      'a private note with ginger',
      'banana bread',
      'steamed broccoli',
    ]);
    expect(matches, {
      168462: 'spinach',
      171688: 'apple',
      171689: 'apple without skin',
    });
    final ids = matches.keys.toSet();
    final rest = reference
        .rawFoods('', skipIds: ids)
        .map((s) => reference.lookup(s)!.id)
        .toList();
    final all = reference
        .rawFoods('')
        .map((s) => reference.lookup(s)!.id)
        .toSet();
    expect({...ids, ...rest}, all);
    expect(rest.length + ids.length, all.length);
    expect(reference.rawFoods('peeled apple', skipIds: ids), isEmpty);
    final related = reference.rawFoods('spinach', skipIds: ids);
    expect(related, contains('new zealand spinach'));
    expect(related, isNot(contains('spinach')));
    expect(related, isNot(contains('baby spinach')));
  });

  testWidgets('raw kitchen shortcuts never reuse a recorded amount', (
    tester,
  ) async {
    InventoryItem lot(String name, [FreshnessStatus? status]) => InventoryItem(
      id: name,
      name: name,
      quantity: 375,
      unit: 'g',
      category: FoodCategory.produce,
      storageLocation: StorageLocation.fridge,
      purchaseDate: DateTime.now(),
      manualStatus: status,
    );
    await open(tester, [
      lot('Tomatoes'),
      lot('Tomato'),
      lot('Cooked celery'),
      lot('Bananas', FreshnessStatus.expired),
      lot('Mango', FreshnessStatus.frozen),
    ]);
    expect(find.text('In your kitchen'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Tomatoes')).dy,
      lessThan(tester.getTopLeft(find.text('Abiyuch')).dy),
    );
    final field = find.byType(TextField);
    await tester.enterText(field, 'banana');
    await tester.pumpAndSettle();
    expect(find.text('In your kitchen'), findsNothing);
    expect(find.text('Banana'), findsOneWidget);
    expect(find.text('Tomatoes'), findsNothing);
    await tester.enterText(field, '');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tomatoes'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    expect(find.byType(Table), findsNothing);
    expect(find.textContaining('375'), findsNothing);
  });

  testWidgets(
    'only a selected food and an explicit measured weight produce a table',
    (tester) async {
      await open(tester);
      final field = find.byType(TextField);
      Future<void> type(String value) async {
        await tester.enterText(field, value);
        await tester.pumpAndSettle();
      }

      Future<void> tap(String text) async {
        await tester.ensureVisible(find.text(text));
        await tester.pumpAndSettle();
        await tester.tap(find.text(text));
        await tester.pumpAndSettle();
      }

      await type('fried apple');
      expect(find.text('No matches'), findsOneWidget);
      await type('raw spinach');
      expect(find.text('Spinach'), findsOneWidget);
      expect(find.text('Baby spinach'), findsNothing);
      await type('apple with skin');
      expect(find.text('Apple with skin'), findsOneWidget);
      expect(find.text('Apple without skin'), findsNothing);
      await type('apple');
      expect(find.text('Apple with skin'), findsOneWidget);
      await tap('Apple without skin');
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      for (final invalid in ['', '0', '-13', '1.5', '12g', '5001']) {
        await type(invalid);
        await tap('Show nutrition');
        expect(
          find.textContaining('whole number'),
          findsOneWidget,
          reason: invalid,
        );
        expect(find.byType(Table), findsNothing);
      }
      await type('125');
      await tap('Show nutrition');
      expect(find.text('≈ 60 kcal'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -250));
      await tester.pumpAndSettle();
      expect(find.text('USDA · FDC 171689'), findsOneWidget);
      await type('175');
      expect(find.byType(Table), findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('≈ 84 kcal'), findsOneWidget);
      await tap('Choose another food');
      await tap('Apple with skin');
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      expect(find.byType(Table), findsNothing);
      await type('125');
      await tap('Show nutrition');
      expect(find.text('≈ 65 kcal'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'missing fiber stays absent and closing a lookup drops the weight',
    (tester) async {
      await open(tester);
      await tester.enterText(find.byType(TextField), 'stalks');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Broccoli stalks'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '100');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('≈ 28 kcal'), findsOneWidget);
      expect(find.text('Fiber'), findsNothing);
      expect(find.text('≈ 27 mg'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(NutritionLookup), findsNothing);
      await tester.tap(find.text('Check nutrition'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      expect(find.byType(Table), findsNothing);
    },
  );
}
