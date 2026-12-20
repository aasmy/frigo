import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/services/nutrition.dart';
import 'package:pantry_ai/features/assistant/kitchen_answers.dart';
import 'package:pantry_ai/features/assistant/nutrition_lookup.dart';
import 'package:pantry_ai/l10n/strings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Nutrition reference;
  setUpAll(() async => reference = await Nutrition.load());

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(350, 670);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [nutritionProvider.overrideWith((_) => reference)],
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
