import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/inventory_item.dart';
import 'package:pantry_ai/core/models/recipe.dart';
import 'package:pantry_ai/core/providers/service_providers.dart';
import 'package:pantry_ai/core/repositories/inventory_repository.dart';
import 'package:pantry_ai/core/repositories/recipe_repository.dart';
import 'package:pantry_ai/core/services/local_store.dart';

void main() {
  late ProviderContainer container;
  late InventoryNotifier kitchen;
  final now = DateTime.now();
  InventoryItem milk(String id, int days) => InventoryItem(
    id: id,
    name: 'Milk',
    category: FoodCategory.dairy,
    quantity: 2,
    unit: 'L',
    storageLocation: StorageLocation.fridge,
    purchaseDate: now,
    estimatedExpirationDate: now.add(Duration(days: days)),
  );
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final store = LocalStore(await SharedPreferences.getInstance());
    container = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);
    kitchen = container.read(inventoryProvider.notifier);
    kitchen.addItem(milk('first', 1));
    kitchen.addItem(milk('second', 4));
    kitchen.addItem(milk('past', -2));
  });
  test('receipt comparison recognizes existing food across languages', () {
    for (final name in [
      'سبانخ',
      'Cebolla',
      'طماطم',
      'Huevos',
      'Almond milk',
      'Tomato Paste',
      'Eggplant',
    ]) {
      kitchen.addItem(milk(name, 2).copyWith(normalizedName: name));
    }
    for (final pair in [
      ('Baby Spinach', 'سبانخ'),
      ('Yellow Onions', 'Cebolla'),
      ('Roma Tomatoes', 'طماطم'),
      ('Large Eggs', 'Huevos'),
    ]) {
      expect(kitchen.matching(pair.$1).single.id, pair.$2);
    }
    expect(
      kitchen.matching('2% Milk').map((i) => i.id),
      unorderedEquals(['first', 'second']),
    );
    expect(kitchen.matching('حليب'), hasLength(2));
    expect(kitchen.matching('   '), isEmpty);
  });
  test('receipt comparison separates different varieties and cuts', () {
    for (final name in [
      'Red Onions',
      'Brown Rice',
      'Chicken Breast',
      'Tomato Paste',
      'Eggplant',
    ]) {
      kitchen.addItem(milk(name, 2).copyWith(normalizedName: name));
    }
    for (final name in [
      'Yellow onion',
      'White rice',
      'Chicken thighs',
      'Tomatoes',
      'Egg',
    ]) {
      expect(kitchen.matching(name), isEmpty, reason: name);
    }
    expect(kitchen.matching('cebolla roja').single.id, 'Red Onions');
  });
  test('translated ingredients select the earliest matching lot only', () {
    kitchen.addItem(milk('almond', 0).copyWith(normalizedName: 'Almond milk'));
    kitchen.addItem(milk('tomato', 1).copyWith(normalizedName: 'طماطم'));
    expect(kitchen.forCooking(['Leche', 'حليب', 'Tomates']).map((i) => i.id), [
      'first',
      'tomato',
    ]);
  });
  test(
    'a dated variety takes priority over a later plain label when cooking',
    () {
      kitchen.addItem(
        milk('label', 7).copyWith(
          normalizedName: '2% Milk',
          packageDate: DateTime(now.year, now.month, now.day),
        ),
      );
      expect(kitchen.forCooking(['حليب', 'Milk']).single.id, 'label');
      kitchen.updateItem(
        kitchen
            .byId('label')!
            .copyWith(storageLocation: StorageLocation.freezer),
      );
      expect(kitchen.forCooking(['Leche']).single.id, 'first');
    },
  );
  test('the older purchase wins when the same food has the same end date', () {
    kitchen.addItem(
      milk(
        'older',
        1,
      ).copyWith(purchaseDate: DateTime(now.year, now.month, now.day - 1)),
    );
    expect(kitchen.forCooking(['Milk']).single.id, 'older');
  });
  test('one grocery lot per ingredient, ignoring past estimates', () {
    expect(kitchen.forCooking(['milk', 'Milk']).single.id, 'first');
  });
  test('a freezer move cannot hide a past estimate or printed date', () {
    final label = milk(
      'label',
      4,
    ).copyWith(packageDate: DateTime(now.year, now.month, now.day - 1));
    kitchen.addItem(label);
    for (final id in ['label', 'past']) {
      expect(kitchen.moveToFreezer(id), isFalse);
      kitchen.applyConsumption([
        ConsumptionChange(itemId: id, action: ConsumptionAction.froze),
      ]);
      expect(kitchen.byId(id)!.status, FreshnessStatus.expired);
      expect(kitchen.byId(id)!.storageLocation, StorageLocation.fridge);
    }
    expect(
      kitchen.matching('Milk').map((i) => i.id),
      unorderedEquals(['first', 'second']),
    );
    expect(kitchen.moveToFreezer('missing'), isFalse);
    expect(kitchen.moveToFreezer('first'), isTrue);
    expect(kitchen.byId('first')!.status, FreshnessStatus.frozen);
    expect(kitchen.moveToFreezer('first'), isFalse);
  });

  test('partial and finished quantities can be undone together', () {
    final undo = kitchen.applyConsumption(const [
      ConsumptionChange(itemId: 'first', action: ConsumptionAction.usedAll),
      ConsumptionChange(
        itemId: 'second',
        action: ConsumptionAction.usedSome,
        remainingQuantity: .25,
      ),
    ]);
    expect(kitchen.byId('first'), isNull);
    expect(kitchen.byId('second')!.quantity, .25);
    undo();
    undo();
    expect(container.read(inventoryProvider).length, 3);
    expect(kitchen.byId('first')!.quantity, 2);
    expect(kitchen.byId('second')!.quantity, 2);
  });
  test(
    'undo keeps later edits and a missing amount never guesses a portion',
    () {
      final undo = kitchen.applyConsumption(const [
        ConsumptionChange(itemId: 'first', action: ConsumptionAction.usedSome),
        ConsumptionChange(
          itemId: 'second',
          action: ConsumptionAction.usedSome,
          remainingQuantity: 1,
        ),
      ]);
      expect(kitchen.byId('first')!.quantity, 2);
      kitchen.updateItem(kitchen.byId('second')!.copyWith(quantity: .75));
      undo();
      expect(kitchen.byId('second')!.quantity, .75);
    },
  );
  test('a meal records only the ingredients marked used', () {
    final history = container.read(recipeHistoryProvider.notifier);
    final undo = history.record(
      const Recipe(
        id: 'r',
        title: 'Pasta',
        cookingMinutes: 20,
        ingredients: [RecipeIngredient(name: 'Oil', available: true)],
        steps: [],
      ),
      used: ['Milk'],
    );
    expect(container.read(recipeHistoryProvider).single.ingredientsUsed, [
      'Milk',
    ]);
    undo();
    expect(container.read(recipeHistoryProvider), isEmpty);
  });
}
