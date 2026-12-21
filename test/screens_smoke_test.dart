import 'package:pantry_ai/l10n/strings.dart';
import 'package:pantry_ai/core/config/demo_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pantry_ai/core/config/app_config.dart';
import 'package:pantry_ai/core/services/ads/ads_config.dart';
import 'package:pantry_ai/core/providers/service_providers.dart';
import 'package:pantry_ai/core/services/ai/ai_service.dart';
import 'package:pantry_ai/core/services/ai/mock_ai_service.dart';
import 'package:pantry_ai/core/services/local_store.dart';
import 'package:pantry_ai/core/services/notifications/notification_scheduler.dart';
import 'package:pantry_ai/core/services/notifications/notification_service.dart';
import 'package:pantry_ai/core/theme/app_theme.dart';
import 'package:pantry_ai/features/assistant/assistant_screen.dart';
import 'package:pantry_ai/features/assistant/assistant_controller.dart';
import 'package:pantry_ai/features/inventory/kitchen_screen.dart';
import 'package:pantry_ai/features/inventory/inventory_item_details_screen.dart';
import 'package:pantry_ai/core/repositories/inventory_repository.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/inventory_item.dart';
import 'package:pantry_ai/features/home/home_screen.dart';
import 'package:pantry_ai/features/paywall/paywall_screen.dart';
import 'package:pantry_ai/features/recipes/recipes_screen.dart';
import 'package:pantry_ai/features/shopping/shopping_list_screen.dart';
import 'package:pantry_ai/core/models/user_preferences.dart';
import 'package:pantry_ai/core/repositories/preferences_repository.dart';
import 'package:pantry_ai/shared/widgets/reminder_switch.dart';

class _Reminders implements NotificationService {
  int requests = 0;

  @override
  Future<bool> requestPermission() async => ++requests > 1;

  @override
  Future<void> replace(
    List<Reminder> reminders,
    AppLocalizations strings,
  ) async {}
}

Future<Widget> _host(
  Widget child, {
  List<InventoryItem>? stock,
  NotificationService? reminders,
}) async {
  AppConfig.networkImagesEnabled = false;
  AppConfig.notificationsEnabled = false;
  AdsConfig.enabled = false;
  AppConfig.aiEnabled = false;
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await LocalStore(prefs).writeList(
    LocalStore.kInventory,
    (stock ?? DemoData.inventory()).map((e) => e.toJson()).toList(),
  );
  return ProviderScope(
    overrides: [
      localStoreProvider.overrideWithValue(LocalStore(prefs)),
      if (reminders != null)
        notificationSchedulerProvider.overrideWithValue(
          NotificationScheduler(reminders),
        ),
      aiServiceProvider.overrideWithValue(
        MockAiService(latency: Duration.zero) as AiService,
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: AppTheme.light(),
      home: child,
    ),
  );
}

void main() {
  for (final option in [0, 1]) {
    testWidgets(
      'denial stays visible below reminder $option on a short screen',
      (tester) async {
        await tester.pumpWidget(
          await _host(
            Scaffold(
              body: SizedBox(
                width: 350,
                height: 210,
                child: ListView(
                  children: const [
                    SizedBox(height: 130),
                    ReminderControls(),
                    SizedBox(height: 260),
                  ],
                ),
              ),
            ),
            reminders: _Reminders(),
          ),
        );
        await tester.pumpAndSettle();
        final tile = find.byType(SwitchListTile).at(option);
        await Scrollable.ensureVisible(tester.element(tile), alignment: 1);
        await tester.pumpAndSettle();
        await tester.tap(tile);
        await tester.pumpAndSettle();
        final notice = find.textContaining('Notifications are off');
        expect(notice.hitTestable(), findsOneWidget);
        expect(tester.getBottomLeft(notice).dy, lessThanOrEqualTo(210));
        expect(
          tester.getTopLeft(notice).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(tile).dy),
        );
        expect(tester.widget<SwitchListTile>(tile).value, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'the home bell opens reminder choices and handles permission denial',
    (tester) async {
      final reminders = _Reminders();
      await tester.pumpWidget(
        await _host(const HomeScreen(), reminders: reminders),
      );
      await tester.pumpAndSettle();
      final home = tester.element(find.byType(HomeScreen));
      final container = ProviderScope.containerOf(home, listen: false);
      await tester.tap(find.byTooltip('Reminder settings'));
      await tester.pumpAndSettle();
      expect(find.byType(SwitchListTile), findsNWidgets(2));
      expect(reminders.requests, 0);
      await tester.tap(find.byType(SwitchListTile).first);
      await tester.pumpAndSettle();
      expect(find.textContaining('Notifications are off'), findsOneWidget);
      expect(container.read(preferencesProvider).expiryNotifications, isFalse);
      await tester.tap(find.byType(SwitchListTile).last);
      await tester.pumpAndSettle();
      expect(find.textContaining('Notifications are off'), findsNothing);
      expect(container.read(preferencesProvider).dailyCookIdea, isTrue);
      await tester.tap(find.byType(SwitchListTile).last);
      await tester.pumpAndSettle();
      expect(container.read(preferencesProvider).dailyCookIdea, isFalse);
      expect(reminders.requests, 2);
    },
  );

  testWidgets('opening chat leaves the cooking undo action on home', (
    tester,
  ) async {
    await tester.pumpWidget(await _host(const Scaffold(body: Text('Home'))));
    final home = tester.element(find.text('Home'));
    var undone = false;
    ScaffoldMessenger.of(home).showSnackBar(
      SnackBar(
        content: const Text('Updated 1 item'),
        action: SnackBarAction(label: 'Undo', onPressed: () => undone = true),
      ),
    );
    await tester.pumpAndSettle();
    Navigator.of(
      home,
    ).push(MaterialPageRoute<void>(builder: (_) => const AssistantScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Updated 1 item'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Type a question · Beta'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    Navigator.of(home).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(undone, isTrue);
  });

  testWidgets('chat opens just the latest list and leaves drafts intact', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(await _host(const AssistantScreen()));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('Type a question · Beta');
    Future<void> ask(String q) async {
      await tester.enterText(find.byType(TextField), q);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
    }

    await ask('Any quick vegan dinner options without sesame?');
    expect(find.text('Chickpea Salad'), findsNothing);
    await tap('Show no-cook ideas');
    expect(find.text('Show no-cook ideas'), findsNothing);
    expect(find.text('Hummus'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Are tomatoes on my list?');
    await tester.pumpAndSettle();
    await tap('Cucumber Salad');
    expect(find.text('Are tomatoes on my list?'), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AssistantScreen)),
      listen: false,
    );
    ChatMessage reply() => container.read(assistantProvider).last;
    expect(reply().meal?.shown.last, 'chat-cucumber-salad');
    expect(reply().meal?.filters.noCook, isTrue);
    expect(reply().meal?.filters.diet, DietPreference.vegan);
    expect(find.text('Chickpea Salad'), findsNothing);
    expect(find.textContaining('Check before you start'), findsOneWidget);
    await ask('Give me some recipes using eggs and rice.');
    await tap('Egg Fried Rice');
    expect(reply().meal?.shown.last, 'chat-egg-fried-rice');
    expect(reply().text, contains('Check before you start'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('chat opens the relevant safety chart only on request', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(await _host(const AssistantScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Type a question · Beta'));
    await tester.pumpAndSettle();
    Future<void> send(String question) async {
      await tester.enterText(find.byType(TextField), question);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
    }

    await send('What internal temperature should a chicken breast reach?');
    final cooking = find.text('Check safe temperatures');
    expect(find.textContaining('165°F'), findsNothing);
    await tester.ensureVisible(cooking);
    await tester.tap(cooking);
    await tester.pumpAndSettle();
    expect(find.text('Internal temperatures'), findsOneWidget);
    expect(find.text('165°F / 74°C'), findsNWidgets(3));
    expect(find.text('160°F / 71°C'), findsNWidgets(2));
    expect(find.text('145°F / 63°C, then rest for 3 minutes'), findsOneWidget);
    expect(find.text('145°F / 63°C'), findsOneWidget);
    expect(
      find.textContaining('safe-minimum-internal-temperatures'),
      findsOneWidget,
    );
    await tester.tap(find.byType(CloseButton).last);
    await tester.pumpAndSettle();
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await send('How long can I refrigerate leftover chicken?');
    final cold = find.text('Check cold storage limits');
    expect(find.textContaining('165°F'), findsNothing);
    await tester.ensureVisible(cold);
    await tester.tap(cold);
    await tester.pumpAndSettle();
    expect(find.text('Cold storage'), findsOneWidget);
    expect(find.text('40°F / 4°C or colder'), findsOneWidget);
    expect(find.text('0°F / −18°C or colder'), findsOneWidget);
    expect(find.text('3–4 days'), findsOneWidget);
    expect(find.text('1–2 days'), findsNWidgets(2));
    expect(find.text('3–5 days'), findsOneWidget);
    expect(find.textContaining('cold-food-storage-charts'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('portion undo stays with the selected purchase', (tester) async {
    InventoryItem lot(String id, double count) => InventoryItem(
      id: id,
      name: 'Tomatoes',
      category: FoodCategory.produce,
      quantity: count,
      unit: 'piece',
      storageLocation: StorageLocation.counter,
      purchaseDate: DateTime.now(),
    );
    await tester.pumpWidget(
      await _host(
        const Scaffold(body: Text('Purchases')),
        stock: [lot('first', 3), lot('second', 1)],
      ),
    );
    final home = tester.element(find.text('Purchases'));
    final kitchen = ProviderScope.containerOf(
      home,
      listen: false,
    ).read(inventoryProvider.notifier);
    Future<void> open(String id) async {
      Navigator.of(home).push(
        MaterialPageRoute<void>(
          builder: (_) => InventoryItemDetailsScreen(itemId: id),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> consume() async {
      await tester.tap(find.text('Used some'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
    }

    await open('first');
    await consume();
    expect(find.text('Tomatoes · 2 pieces left'), findsOneWidget);
    expect(kitchen.byId('first')!.quantity, 2);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(kitchen.byId('first')!.quantity, 3);
    await consume();
    Navigator.of(home).pop();
    await tester.pumpAndSettle();
    await open('second');
    expect(find.text('Undo'), findsNothing);
    expect(kitchen.byId('first')!.quantity, 2);
    expect(kitchen.byId('second')!.quantity, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('low stock shows the amount and the actual storage label', (
    tester,
  ) async {
    final tomato = InventoryItem(
      id: 'tomato',
      name: 'Tomatoes',
      category: FoodCategory.produce,
      quantity: 1,
      unit: 'piece',
      storageLocation: StorageLocation.counter,
      purchaseDate: DateTime.now(),
    );
    await tester.pumpWidget(
      await _host(const ShoppingListScreen(), stock: [tomato]),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 piece left · Counter'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('local membership does not advertise unavailable limits or ads', (
    tester,
  ) async {
    await tester.pumpWidget(await _host(const Scaffold(body: PaywallScreen())));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Ask Frigo can check groceries'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Subscriptions are not available'),
      findsOneWidget,
    );
    expect(find.text('Banner ads'), findsNothing);
    expect(find.text('Online replies'), findsNothing);
    expect(find.text('Unlimited'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an unknown amount stays blank until the shopper enters it', (
    tester,
  ) async {
    final lot = InventoryItem(
      id: 'produce',
      name: 'Tomatoes',
      category: FoodCategory.produce,
      quantity: 1,
      quantityKnown: false,
      unit: 'piece',
      storageLocation: StorageLocation.counter,
      purchaseDate: DateTime.now(),
    );
    await tester.pumpWidget(
      await _host(InventoryItemDetailsScreen(itemId: lot.id), stock: [lot]),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(InventoryItemDetailsScreen));
    final strings = context.strings;
    final kitchen = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(inventoryProvider.notifier);
    expect(find.textContaining(strings.unknownAmount), findsOneWidget);
    expect(find.text(strings.usedSome), findsNothing);
    for (final amount in ['', '3']) {
      final open = find.text(strings.addAmount);
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      final field = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == strings.quantity,
      );
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      if (amount.isNotEmpty) await tester.enterText(field, amount);
      final save = find.text(strings.saveChanges);
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(kitchen.byId(lot.id)!.quantityKnown, amount.isNotEmpty);
    }
    expect(kitchen.byId(lot.id)!.quantity, 3);
    expect(find.text(strings.usedSome), findsOneWidget);
  });

  testWidgets('add and undo a date on an undated can without losing edits', (
    tester,
  ) async {
    final can = InventoryItem(
      id: 'can',
      name: 'Canned Tuna',
      category: FoodCategory.pantry,
      quantity: 2,
      unit: 'can',
      storageLocation: StorageLocation.pantry,
      purchaseDate: DateTime.now(),
    );
    await tester.pumpWidget(
      await _host(InventoryItemDetailsScreen(itemId: can.id), stock: [can]),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(InventoryItemDetailsScreen));
    final kitchen = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(inventoryProvider.notifier);
    final add = find.text(context.strings.usePackageDate);
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(
      find.text(MaterialLocalizations.of(context).okButtonLabel),
    );
    await tester.pumpAndSettle();
    final updated = kitchen.byId(can.id)!;
    expect(updated.packageDate, isNotNull);
    kitchen.updateItem(updated.copyWith(quantity: 1));
    await tester.pumpAndSettle();
    await tester.tap(find.text(context.strings.undo));
    await tester.pumpAndSettle();
    expect(kitchen.byId(can.id)!.trackedDate, isNull);
    expect(kitchen.byId(can.id)!.quantity, 1);
  });

  testWidgets('Home screen renders with demo data', (tester) async {
    await tester.pumpWidget(await _host(const HomeScreen()));
    await tester.pumpAndSettle();
    expect(find.textContaining('Use soon'), findsWidgets);
    expect(find.textContaining('What to make today'), findsOneWidget);
  });

  testWidgets('home distinguishes filtered dishes from missing groceries', (
    tester,
  ) async {
    await tester.pumpWidget(
      await _host(
        const HomeScreen(),
        stock: [
          InventoryItem(
            id: 'breakfast',
            name: 'Greek yogurt',
            quantity: 1,
            unit: 'tub',
            category: FoodCategory.dairy,
            storageLocation: StorageLocation.fridge,
            purchaseDate: DateTime.now(),
            imageUrl: 'local',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomeScreen)),
      listen: false,
    );
    final preferences = container.read(preferencesProvider.notifier);
    preferences.update(
      (p) => p.copyWith(
        diet: DietPreference.vegan,
        maxCookingTime: MaxCookingTime.under15,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No matching meals'), findsOneWidget);
    expect(find.text('View preferences'), findsOneWidget);
    expect(find.textContaining('Add a few groceries'), findsNothing);
    preferences.update((p) => p.copyWith(maxCookingTime: MaxCookingTime.any));
    await tester.pumpAndSettle();
    expect(find.text('Add food manually'), findsOneWidget);
    expect(find.text('View preferences'), findsNothing);
    preferences.update((p) => p.copyWith(diet: DietPreference.none));
    await tester.pumpAndSettle();
    expect(find.text('Greek Yogurt Breakfast Bowl'), findsOneWidget);
    expect(find.text('No matching meals'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a breakfast match stays available without a dinner label', (
    tester,
  ) async {
    await tester.pumpWidget(
      await _host(
        const HomeScreen(),
        stock: [
          InventoryItem(
            id: 'morning',
            name: 'Greek yogurt',
            quantity: 1,
            unit: 'tub',
            category: FoodCategory.dairy,
            storageLocation: StorageLocation.fridge,
            purchaseDate: DateTime.now(),
            imageUrl: 'local',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('What to make today'), findsOneWidget);
    expect(find.text('Greek Yogurt Breakfast Bowl'), findsOneWidget);
    expect(find.textContaining('tonight'), findsNothing);
  });

  testWidgets('Use soon recipes follow the live kitchen and manual status', (
    tester,
  ) async {
    InventoryItem item(String name, FreshnessStatus status) => InventoryItem(
      id: name,
      name: name,
      quantity: 1,
      unit: 'piece',
      category: FoodCategory.pantry,
      storageLocation: StorageLocation.fridge,
      purchaseDate: DateTime.now(),
      manualStatus: status,
      imageUrl: 'local',
    );
    final yogurt = item('Greek yogurt', FreshnessStatus.useSoon);
    final pasta = item('Pasta', FreshnessStatus.fresh);
    await tester.pumpWidget(
      await _host(const RecipesScreen(), stock: [yogurt, pasta]),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(RecipesScreen));
    final kitchen = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(inventoryProvider.notifier);
    expect(find.text('High protein'), findsNothing);
    final filter = find.text('Use soon').first;
    await tester.ensureVisible(filter);
    await tester.pumpAndSettle();
    await tester.tap(filter);
    await tester.pumpAndSettle();
    expect(find.text('Greek Yogurt Breakfast Bowl'), findsOneWidget);
    expect(find.text('Tomato & Spinach Pasta'), findsNothing);
    kitchen.updateItem(yogurt.copyWith(manualStatus: FreshnessStatus.fresh));
    await tester.pumpAndSettle();
    expect(find.text(context.strings.noUseSoonRecipes), findsOneWidget);
    kitchen.updateItem(pasta.copyWith(manualStatus: FreshnessStatus.useSoon));
    await tester.pumpAndSettle();
    expect(find.text('Greek Yogurt Breakfast Bowl'), findsNothing);
    expect(find.text(context.strings.noUseSoonRecipes), findsNothing);
    expect(find.textContaining('Pasta'), findsWidgets);
  });

  testWidgets('a shell message cannot block choosing a diet', (tester) async {
    await tester.pumpWidget(
      await _host(
        Scaffold(
          body: Navigator(
            onGenerateRoute: (_) =>
                MaterialPageRoute<void>(builder: (_) => const RecipesScreen()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final screen = tester.element(find.byType(RecipesScreen));
    final container = ProviderScope.containerOf(screen, listen: false);
    ScaffoldMessenger.of(
      screen,
    ).showSnackBar(const SnackBar(content: Text('Added bread')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Diet'));
    await tester.pumpAndSettle();
    final option = find.text('Pescatarian');
    expect(
      ModalRoute.of(tester.element(option))!.navigator,
      Navigator.of(screen, rootNavigator: true),
    );
    await tester.tap(option);
    await tester.pumpAndSettle();
    expect(
      container.read(preferencesProvider).diet,
      DietPreference.pescatarian,
    );
    expect(find.byType(RecipesScreen), findsOneWidget);
  });

  testWidgets('Kitchen screen lists seeded items', (tester) async {
    await tester.pumpWidget(await _host(const KitchenScreen()));
    await tester.pumpAndSettle();
    expect(find.text('My Kitchen'), findsOneWidget);
    expect(find.text('Chicken Breast'), findsWidgets);
  });
}
