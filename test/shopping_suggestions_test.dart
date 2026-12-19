import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pantry_ai/core/providers/service_providers.dart';
import 'package:pantry_ai/core/repositories/shopping_repository.dart';
import 'package:pantry_ai/core/services/local_store.dart';
import 'package:pantry_ai/core/config/app_config.dart';
import 'package:pantry_ai/core/config/demo_data.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/shopping_list_item.dart';
import 'package:pantry_ai/core/services/recipes/ingredients.dart';
import 'package:pantry_ai/core/models/receipt.dart';
import 'package:pantry_ai/core/models/receipt_item.dart';
import 'package:pantry_ai/core/services/shopping/shopping_suggestions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'recipe measures survive storage without changing ingredient identity',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = LocalStore(await SharedPreferences.getInstance());
      ProviderContainer openList() {
        final container = ProviderContainer(
          overrides: [localStoreProvider.overrideWithValue(store)],
        );
        addTearDown(container.dispose);
        return container;
      }

      final first = openList().read(shoppingListProvider.notifier);
      expect(first.addNeed('Penne', recipeMeasure: ' 250 g '), isTrue);
      expect(first.addNeed('Penne pasta', recipeMeasure: '2 cups'), isFalse);
      expect(first.addNeed('Peas', recipeMeasure: '½ cup'), isTrue);
      final container = openList();
      final items = container.read(shoppingListProvider);
      expect(items.first.recipeMeasure, '½ cup');
      expect(items.last.recipeMeasure, '250 g');
      final list = container.read(shoppingListProvider.notifier);
      list.toggleComplete(items.last.id);
      list.addNeed('Penne', recipeMeasure: '300 g');
      final reopened = container.read(shoppingListProvider).first;
      expect(reopened.id, items.last.id);
      expect(reopened.recipeMeasure, '300 g');
      list.toggleComplete(reopened.id);
      list.addNeed('Penne');
      expect(container.read(shoppingListProvider).first.recipeMeasure, isNull);
    },
  );

  test(
    'remove and undo preserve a checked row without duplicating a new need',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = LocalStore(await SharedPreferences.getInstance());
      final container = ProviderContainer(
        overrides: [localStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      final list = container.read(shoppingListProvider.notifier);
      ShoppingListItem row() => container.read(shoppingListProvider).single;
      list.addNeed('Milk', recipeMeasure: '2 L');
      list.toggleComplete(row().id);
      final checked = row();
      final undo = list.remove(checked.id);
      expect(container.read(shoppingListProvider), isEmpty);
      undo();
      expect(row().toJson(), checked.toJson());
      final restore = list.remove(checked.id);
      list.addNeed('Leche', recipeMeasure: '1 L');
      restore();
      expect(row().recipeMeasure, '1 L');
      expect(row().completed, isFalse);
    },
  );

  test(
    'reopening an old purchase puts it first even after a restart',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = LocalStore(await SharedPreferences.getInstance());
      await store.writeList(LocalStore.kShopping, [
        for (final name in ['Eggs', 'Apples', 'Milk'])
          ShoppingListItem(
            id: name,
            name: name,
            completed: name == 'Milk',
            createdAt: DateTime(2026, 1, name == 'Milk' ? 1 : 2),
          ).toJson(),
      ]);
      ShoppingListNotifier open() {
        final container = ProviderContainer(
          overrides: [localStoreProvider.overrideWithValue(store)],
        );
        addTearDown(container.dispose);
        return container.read(shoppingListProvider.notifier);
      }

      final list = open();
      expect(list.addNeed('Leche'), isTrue);
      for (final active in [list, open()]) {
        final rows = active.section(ShoppingSection.need);
        expect(rows.map((row) => row.id), ['Milk', 'Eggs', 'Apples']);
        expect(rows.first.completed, isFalse);
        expect(rows.first.createdAt, DateTime(2026, 1, 1));
      }
    },
  );

  test(
    'undo restores the recipe order without reverting later changes',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = LocalStore(await SharedPreferences.getInstance());
      final batch = ['Basil', 'Peas', 'Penne', 'Espaguetis'];
      await store.writeList(LocalStore.kShopping, [
        for (final name in batch)
          ShoppingListItem(
            id: name,
            name: name,
            createdAt: DateTime(2026),
          ).toJson(),
      ]);
      final container = ProviderContainer(
        overrides: [localStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      final list = container.read(shoppingListProvider.notifier);
      Iterable<String> rows() =>
          list.section(ShoppingSection.need).map((item) => item.name);
      expect(rows(), batch);
      final undo = list.remove('Peas');
      list.editNeed('Basil', 'Fresh basil');
      list.addNeed('Milk');
      undo();
      expect(rows(), ['Milk', 'Fresh basil', 'Peas', 'Penne', 'Espaguetis']);
      list.toggleComplete('Basil');
      list.toggleComplete('Penne');
      final clearUndo = list.clearCompleted();
      expect(rows(), ['Milk', 'Peas', 'Espaguetis']);
      list.remove('Espaguetis');
      clearUndo();
      expect(rows(), ['Milk', 'Peas', 'Fresh basil', 'Penne']);
      list.toggleComplete('Basil');
      list.toggleComplete('Penne');
      expect(rows(), ['Milk', 'Fresh basil', 'Peas', 'Penne']);
      expect(
        store.readList(LocalStore.kShopping).map((row) => row['name']),
        rows(),
      );
    },
  );

  test(
    'editing a shopping need preserves identity, checkmarks and precise amounts',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = LocalStore(await SharedPreferences.getInstance());
      final container = ProviderContainer(
        overrides: [localStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      final list = container.read(shoppingListProvider.notifier);
      ShoppingListItem row() => container.read(shoppingListProvider).first;
      list.addNeed('Leche');
      list.addNeed('Pennee', quantity: 1.125, unit: 'kg');
      final original = row();
      list.toggleComplete(original.id);
      expect(list.editNeed(original.id, ' حليب '), isFalse);
      expect(list.editNeed(original.id, '   '), isFalse);
      expect(list.editNeed('gone', 'Bread'), isFalse);
      expect(row().name, 'Pennee');
      expect(list.editNeed(original.id, ' Penne '), isTrue);
      expect(row().name, 'Penne');
      expect(row().quantity, 1.125);
      expect(row().unit, 'kg');
      expect(list.editNeed(original.id, 'Penne', measure: ' ½ bag '), isTrue);
      final saved = ShoppingListItem.fromJson(
        store.readList(LocalStore.kShopping).first,
      );
      expect(saved.completed, isTrue);
      expect(saved.id, original.id);
      expect(saved.createdAt, original.createdAt);
      expect(saved.quantity, isNull);
      expect(saved.unit, isNull);
      expect(saved.recipeMeasure, '½ bag');
      expect(list.editNeed(original.id, 'Penne', measure: ' '), isTrue);
      expect(row().quantityLabel, isNull);
    },
  );

  test(
    'a completed suggestion stays cleared and undo restores it once',
    () async {
      AppConfig.networkImagesEnabled = false;
      addTearDown(() => AppConfig.networkImagesEnabled = true);
      SharedPreferences.setMockInitialValues({});
      final store = LocalStore(await SharedPreferences.getInstance());
      await store.writeList(
        LocalStore.kInventory,
        DemoData.inventory().map((e) => e.toJson()).toList(),
      );
      final container = ProviderContainer(
        overrides: [localStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      final list = container.read(shoppingListProvider.notifier);
      final idea = container.read(shoppingSuggestionsProvider).first;
      expect(list.addNeed(idea.name), isTrue);
      expect(list.addNeed(' ${idea.name.toUpperCase()} '), isFalse);
      list.toggleComplete(container.read(shoppingListProvider).single.id);
      final undo = list.clearCompleted();
      expect(container.read(shoppingListProvider), isEmpty);
      expect(
        container.read(shoppingSuggestionsProvider).map((s) => s.name),
        isNot(contains(idea.name)),
      );
      undo();
      expect(container.read(shoppingListProvider).single.completed, isTrue);
      expect(list.addNeed(idea.name), isTrue);
      expect(container.read(shoppingListProvider).single.completed, isFalse);
    },
  );
  test(
    'translated shopping needs reuse the first label and reopen once',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = LocalStore(await SharedPreferences.getInstance());
      final container = ProviderContainer(
        overrides: [localStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      final list = container.read(shoppingListProvider.notifier);
      expect(list.addNeed('Milk'), isTrue);
      expect(list.addNeed('حَلِيب'), isFalse);
      final original = container.read(shoppingListProvider).single;
      list.toggleComplete(original.id);
      expect(list.addNeed('Leche'), isTrue);
      final reopened = container.read(shoppingListProvider).single;
      expect(reopened.id, original.id);
      expect(reopened.name, 'Milk');
      expect(reopened.completed, isFalse);
      for (final name in [
        'Almond Milk',
        '2% Milk',
        'Brown Rice',
        'White rice',
        'Red onion',
        'Yellow onions',
        'Spaghetti',
        'Penne',
      ]) {
        expect(list.addNeed(name), isTrue, reason: name);
      }
      for (final name in [
        'arroz   integral',
        'بصل أحمر',
        'Espaguetis',
        'Penne pasta',
      ]) {
        expect(list.addNeed(name), isFalse, reason: name);
      }
    },
  );

  test('recipe checkmarks respect specific varieties and active needs', () {
    ShoppingListItem entry(String name) =>
        ShoppingListItem(id: name, name: name, createdAt: DateTime(2026));
    final listed = listedIngredients([
      entry('Espaguetis'),
      entry('بصل أحمر'),
      entry('Rice'),
      entry('Penne').copyWith(completed: true),
      entry('Eggs').copyWith(section: ShoppingSection.suggested),
    ]);
    for (final name in ['Spaghetti', 'Pasta', 'Red Onion', 'Cebolla', 'أرز']) {
      expect(listed, contains(shoppingKey(name)), reason: name);
    }
    for (final name in ['Penne pasta', 'Yellow Onion', 'Brown rice', 'Eggs']) {
      expect(listed, isNot(contains(shoppingKey(name))), reason: name);
    }
  });

  test('suggestions skip listed translations and count equivalent batches', () {
    final garlic = DemoData.inventory().firstWhere((i) => i.name == 'Garlic');
    expect(
      ShoppingSuggestionEngine.compute(
        inventory: [garlic],
        alreadyListed: {'Ajo'},
      ),
      isEmpty,
    );
    expect(
      ShoppingSuggestionEngine.compute(
        inventory: [
          garlic,
          garlic.copyWith(normalizedName: 'ثوم'),
        ],
        alreadyListed: {},
      ),
      isEmpty,
    );
  });

  test('an empty kitchen does not imply a list of missing staples', () {
    final suggestions = ShoppingSuggestionEngine.compute(
      inventory: const [],
      alreadyListed: const {},
    );
    expect(suggestions, isEmpty);
  });

  test('a stocked kitchen still suggests items missing from the list', () {
    final inventory = DemoData.inventory();
    final first = ShoppingSuggestionEngine.compute(
      inventory: inventory,
      alreadyListed: const {},
    ).first;
    final remaining = ShoppingSuggestionEngine.compute(
      inventory: inventory,
      alreadyListed: {first.name.toLowerCase()},
    );
    expect(remaining, isNotEmpty);
    expect(remaining.map((s) => s.name), isNot(contains(first.name)));
  });

  test(
    'the sample kitchen uses quantities rather than invented missing staples',
    () {
      final ideas = ShoppingSuggestionEngine.compute(
        inventory: DemoData.inventory(),
        alreadyListed: {},
      );
      expect(ideas.map((i) => i.name), ['Baby Spinach', 'Garlic']);
      expect(ideas.first.reason, isA<UseSoon>());
      expect((ideas.first.reason as UseSoon).item.quantityLabel, '1 bag');
      expect(ideas.last.reason, isA<LowStock>());
      expect((ideas.last.reason as LowStock).item.quantityLabel, '1 bulb');
      expect(ideas.map((i) => i.reason).toSet(), hasLength(ideas.length));
    },
  );

  test('the cap and deduplication apply after excluding the shopping list', () {
    final bulb = DemoData.inventory().firstWhere((i) => i.name == 'Garlic');
    final items = [
      'a',
      'b',
      'c',
      'd',
      'e',
      'f',
    ].map((name) => bulb.copyWith(normalizedName: name)).toList();
    final ideas = ShoppingSuggestionEngine.compute(
      inventory: [...items, items.first],
      alreadyListed: {' B '},
    );
    expect(ideas, hasLength(3));
    expect(
      ideas.map((i) => i.name),
      isNot(anyOf(contains('a'), contains('b'))),
    );
  });

  final today = DateTime(2026, 6, 1);
  Receipt trip(int days, {bool included = true}) => Receipt(
    id: '$days',
    merchant: 'Market',
    purchaseDate: today.subtract(Duration(days: days)),
    createdAt: today,
    items: [
      ReceiptItem(
        id: 'one',
        rawName: 'BREAD',
        normalizedName: 'Bread',
        category: FoodCategory.bakery,
        quantity: 1,
        unit: 'loaf',
        isFood: true,
        included: included,
        confidence: 1,
      ),
    ],
  );
  List<ShoppingSuggestion> compute(
    List<Receipt> receipts, {
    Set<String> listed = const {},
  }) => ShoppingSuggestionEngine.compute(
    inventory: DemoData.inventory(),
    alreadyListed: listed,
    receipts: receipts,
    now: today,
  ).where((s) => s.name == 'Bread').toList();

  test('a regular purchase may be suggested when due and absent', () {
    final receipts = [trip(42), trip(14), trip(28)];
    final reason = compute(receipts).single.reason as RepeatPurchase;
    expect(reason.interval, 14);
    expect(reason.elapsed, 14);
    expect(compute(receipts, listed: {'bread'}), isEmpty);
  });

  test(
    'irregular, incomplete and stale receipts do not invent buying habits',
    () {
      expect(compute([trip(7), trip(7), trip(14)]), isEmpty);
      expect(compute([trip(7), trip(14), trip(21, included: false)]), isEmpty);
      expect(compute([trip(7), trip(14), trip(40)]), isEmpty);
      expect(compute([trip(2), trip(9), trip(16)]), isEmpty);
      expect(compute([trip(35), trip(42), trip(49)]), isEmpty);
    },
  );
}
