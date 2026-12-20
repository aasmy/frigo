import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/models/user_preferences.dart';
import 'package:pantry_ai/core/models/inventory_item.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/recipe.dart';
import 'package:pantry_ai/core/services/ai/recipe_templates.dart';
import 'package:pantry_ai/core/services/recipes/ingredients.dart';
import 'package:pantry_ai/l10n/recipe_strings.dart';
import 'package:pantry_ai/l10n/strings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('receipt amounts share currency symbols and local decimals', () async {
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    final es = await AppLocalizations.delegate.load(const Locale('es'));
    expect(en.receiptMoney(' usd ').format(0), r'$0.00');
    expect(en.receiptMoney('GBP').format(1.5), '£1.50');
    expect(es.receiptMoney('EUR').format(1.25), contains('1,25'));
    expect(es.receiptMoney('EUR').format(1.25), contains('€'));
    expect(en.receiptMoney('CAD').format(1.25), contains('CAD'));
  });
  test(
    'recipe punctuation follows the line language without editing source text',
    () async {
      final ar = await AppLocalizations.delegate.load(const Locale('ar'));
      final en = await AppLocalizations.delegate.load(const Locale('en'));
      const dish = Recipe(
        id: 'remote',
        title: 'Pasta (for 2)!',
        cookingMinutes: 10,
        ingredients: [],
        steps: ['1. Boil the pasta.'],
      );
      expect(ar.recipeTitle(dish), '\u2068Pasta (for 2)!\u2069');
      expect(
        ar.recipeText(dish.steps.single),
        '\u20681. Boil the pasta.\u2069',
      );
      expect(ar.recipeText('قلّب جيدًا.'), 'قلّب جيدًا.');
      expect(en.recipeText('قلّب جيدًا.'), '\u2068قلّب جيدًا.\u2069');
      expect(en.recipeTitle(dish), dish.title);
      final step = ar.stepsFor(dish).single;
      expect(step, 'Boil the pasta.');
      expect(ar.recipeText(step), '\u2068Boil the pasta.\u2069');
      expect(dish.steps.single, '1. Boil the pasta.');
    },
  );
  for (final code in ['ar', 'es', 'en']) {
    test(
      'past dates distinguish estimates and package dates in $code',
      () async {
        final strings = await AppLocalizations.delegate.load(Locale(code));
        final old = DateTime(2000);
        final item = InventoryItem(
          id: 'a',
          name: 'Milk',
          quantity: 1,
          unit: 'L',
          category: FoodCategory.dairy,
          storageLocation: StorageLocation.fridge,
          purchaseDate: old,
          estimatedExpirationDate: old,
        );
        expect(strings.remaining(item), strings.pastEstimate);
        expect(
          strings.remaining(item.copyWith(packageDate: old)),
          strings.pastLabelDate,
        );
        expect(strings.pastLabelDate, isNot(strings.pastEstimate));
        expect(strings.freshness(FreshnessStatus.expired), strings.overdue);
      },
    );

    test(
      'recipe labels wrap between counts and avoid repeating time in $code',
      () async {
        final strings = await AppLocalizations.delegate.load(Locale(code));
        final grouped = strings.groupedIngredientCounts(2, 1);
        expect(
          grouped.replaceAll('\u00a0', ' '),
          strings.ingredientCounts(2, 1),
        );
        expect(grouped.split(' '), hasLength(2));
        const recipe = Recipe(
          id: 'local-avocado-egg-toast',
          title: 'Avocado Egg Toast',
          cookingMinutes: 8,
          ingredients: [],
          steps: [],
          tags: [
            'Under 15 min',
            'High protein',
            'Low fat',
            'Breakfast',
            'Vegetarian',
          ],
        );
        expect(
          strings.coverSummary(recipe),
          [
            strings.shortMinutes(8),
            strings.breakfastDish,
            strings.vegetarian,
          ].join('   ·   '),
        );
      },
    );

    test('offline recipes retain every step and ingredient in $code', () async {
      final strings = await AppLocalizations.delegate.load(Locale(code));
      for (final t in kRecipeTemplates) {
        final recipe = Recipe(
          id: t.id,
          title: t.title,
          cookingMinutes: t.minutes,
          ingredients: const [],
          steps: t.steps,
          description: t.description,
        );
        final steps = strings.stepsFor(recipe);
        expect(steps, hasLength(t.steps.length));
        final instructions = [
          for (final (index, step) in steps.indexed)
            strings.methodStep(recipe, index, step),
        ];
        final checks = instructions.where(
          (s) => s.contains(strings.minimumInternal),
        );
        if (recipe.id.contains('chicken')) {
          expect(checks.single, contains('74°C\u00a0/\u00a0165°F'));
        } else if (recipe.id.contains('omelette')) {
          expect(checks.single, contains('71°C\u00a0/\u00a0160°F'));
        } else if (recipe.id.contains('salmon')) {
          expect(checks.single, contains('63°C\u00a0/\u00a0145°F'));
        } else {
          expect(checks, isEmpty);
        }
        for (final name in t.allIngredients) {
          expect(ingredientKey(strings.ingredientFor(recipe, name)), name);
        }
        if (code == 'en') {
          expect(steps, t.steps);
          expect(t.tags, isNot(contains('High protein')));
          expect(
            [strings.descriptionFor(recipe), ...steps].join(' '),
            isNot(
              contains(
                RegExp(r'cup of|three-egg|balanced bowl', caseSensitive: false),
              ),
            ),
          );
          expect(strings.descriptionFor(recipe), t.description);
          for (final name in t.allIngredients) {
            expect(strings.ingredientFor(recipe, name).toLowerCase(), name);
          }
        } else {
          expect(strings.descriptionFor(recipe), isNot(t.description));
          for (final step in steps) {
            expect(step, isNotEmpty);
            expect(t.steps, isNot(contains(step)));
          }
          for (final name in t.allIngredients) {
            if (code == 'es' && name == 'pasta') continue;
            expect(
              strings.ingredientFor(recipe, name).toLowerCase(),
              isNot(name),
            );
          }
        }
      }
      const remote = Recipe(
        id: 'remote',
        title: 'Custom recipe',
        cookingMinutes: 8,
        ingredients: [],
        steps: ['Custom step'],
        description: 'Original',
      );
      expect(strings.stepsFor(remote), remote.steps);
      expect(
        strings.methodStep(remote, 1, 'Chicken'),
        strings.recipeText('Chicken'),
      );
      expect(strings.descriptionFor(remote), remote.description);
      expect(strings.ingredientFor(remote, 'Rice'), 'Rice');
    });
    test('regional $code locales resolve all cooking preferences', () async {
      final locale = Locale(code, {'ar': 'SA', 'es': 'MX', 'en': 'GB'}[code]);
      final resolved = basicLocaleListResolution([
        locale,
      ], AppLocalizations.supportedLocales);
      final labels = await AppLocalizations.delegate.load(resolved);
      expect(labels.localeName, code);
      expect(
        DietPreference.values.map(labels.dietLabel).toSet(),
        hasLength(DietPreference.values.length),
      );
      expect(
        MaxCookingTime.values.map(labels.cookingLimit).toSet(),
        hasLength(MaxCookingTime.values.length),
      );
      expect(labels.stepOfFour(3), contains('3'));
    });
  }
  test(
    'Arabic greetings and estimates handle names, dual and plural forms',
    () async {
      final ar = await AppLocalizations.delegate.load(const Locale('ar'));
      expect(ar.greeting(DateTime(2026, 12, 18, 8), 'نور'), 'صباح الخير، نور');
      expect(ar.daysLeft(1), 'بقي يوم');
      expect(ar.daysLeft(2), 'بقي يومان');
      expect(ar.daysLeft(4), contains('أيام'));
      expect(ar.daysLeft(14), contains('يومًا'));
    },
  );
  test(
    'the shared dairy and eggs shelf preserves specific food searches',
    () async {
      final english = await AppLocalizations.delegate.load(const Locale('en'));
      final milk = InventoryItem(
        id: 'a',
        name: 'Milk',
        quantity: 1,
        unit: 'L',
        category: FoodCategory.dairy,
        storageLocation: StorageLocation.fridge,
        purchaseDate: DateTime(2026),
      );
      final eggs = milk.copyWith(name: 'Eggs', unit: 'piece');
      expect(english.foodCategory(eggs.category), 'Dairy & eggs');
      expect(english.matchesFood(milk, 'dairy'), isTrue);
      expect(english.matchesFood(milk, 'egg'), isFalse);
      expect(english.matchesFood(eggs, 'egg'), isTrue);
      expect(english.matchesFood(eggs, 'dairy'), isFalse);
    },
  );

  test('Spanish matches the number of missing ingredients', () async {
    final es = await AppLocalizations.delegate.load(const Locale('es'));
    expect(es.ingredientCounts(3, 1), 'Tienes 3, falta 1');
    expect(es.ingredientCounts(3, 2), 'Tienes 3, faltan 2');
  });
  test(
    'translated shelves and categories match the same stored food',
    () async {
      final item = InventoryItem(
        id: '1',
        name: 'MILK',
        quantity: 1.5,
        unit: 'L',
        category: FoodCategory.dairy,
        storageLocation: StorageLocation.fridge,
        purchaseDate: DateTime(2026),
      );
      final ar = await AppLocalizations.delegate.load(const Locale('ar'));
      final es = await AppLocalizations.delegate.load(const Locale('es'));
      for (final query in ['ثلاجة', 'ألبان', 'milk', 'dairy', 'fridge']) {
        expect(ar.matchesFood(item, kitchenSearchKey(query)), isTrue);
      }
      expect(es.matchesFood(item, 'nevera'), isTrue);
      expect(es.matchesFood(item, 'lacteos'), isTrue);
      expect(
        ar.matchesFood(
          item.copyWith(storageLocation: StorageLocation.freezer),
          'المجمد',
        ),
        isTrue,
      );
      expect(kitchenSearchKey('  Piña  '), 'piña');
      expect(kitchenSearchKey('تُفَّاح'), 'تفاح');
      expect(es.matchesFood(item, 'congelador'), isFalse);
      expect(es.quantityLabel(1.5, 'kg'), '1,5 kg');
      expect(es.quantityLabel(1, 'L'), '1 L');
      expect(es.quantityLabel(250, 'mL'), '250 mL');
      expect(es.unitName('L'), 'L');
      expect(ar.unitName('piece'), 'قطعة');
      expect(es.unitName('custom tray'), 'custom tray');
      expect(ar.itemCount(2), 'صنفان');
    },
  );
  test(
    'grocery counts use local nouns and preserve measured quantities',
    () async {
      final en = await AppLocalizations.delegate.load(const Locale('en'));
      final es = await AppLocalizations.delegate.load(const Locale('es'));
      final ar = await AppLocalizations.delegate.load(const Locale('ar'));
      expect(es.quantityLabel(1, 'piece'), '1 unidad');
      expect(es.quantityLabel(3, 'piece'), '3 unidades');
      expect(es.quantityLabel(2, 'carton'), '2 cartones');
      expect(es.quantityLabel(1.5, 'cup'), '1,5 tazas');
      expect(en.quantityLabel(2, 'loaf'), '2 loaves');
      expect(en.quantityLabel(3, 'box'), '3 boxes');
      expect(ar.quantityLabel(2, 'piece'), 'قطعتان');
      expect(ar.quantityLabel(3, 'bag'), '3 أكياس');
      expect(ar.quantityLabel(12, 'piece'), '12 قطعة');
      expect(ar.quantityLabel(2, 'L'), '2 لتر');
      expect(ar.quantityLabel(2, 'tray'), '2 tray');
      expect(es.quantityLabel(1.25, ''), '1,25');
      expect(en.quantityLabel(0.25, 'kg'), '0.25 kg');
    },
  );
  test(
    'receipt comparisons include every batch and keep units separate',
    () async {
      final en = await AppLocalizations.delegate.load(const Locale('en'));
      final es = await AppLocalizations.delegate.load(const Locale('es'));
      final ar = await AppLocalizations.delegate.load(const Locale('ar'));
      InventoryItem batch(double amount, String unit) => InventoryItem(
        id: '$amount $unit',
        name: 'Milk',
        category: FoodCategory.dairy,
        quantity: amount,
        unit: unit,
        storageLocation: StorageLocation.fridge,
        purchaseDate: DateTime(2026),
      );
      final rows = [batch(1, 'L'), batch(4, 'L'), batch(1.5, 'L')];
      expect(en.stockQuantities([]), isEmpty);
      expect(en.stockQuantities(rows), '6.5 L');
      expect(
        es.stockQuantities([...rows, batch(2, 'carton')]),
        '6,5 L + 2 cartones',
      );
      expect(ar.stockQuantities(rows), '6.5 لتر');
      expect(
        en.stockQuantities([
          batch(500, 'g'),
          batch(1, 'package'),
          batch(250, 'g'),
        ]),
        '750 g + 1 package',
      );
    },
  );

  test('recipe labels find receipt products without renaming them', () async {
    final ar = await AppLocalizations.delegate.load(const Locale('ar'));
    final es = await AppLocalizations.delegate.load(const Locale('es'));
    final milk = InventoryItem(
      id: 'a',
      name: 'MLK 2%',
      normalizedName: '2% Milk',
      quantity: 1,
      unit: 'L',
      category: FoodCategory.dairy,
      storageLocation: StorageLocation.fridge,
      purchaseDate: DateTime(2026),
    );
    expect(ar.matchesFood(milk, kitchenSearchKey('حَلِيب')), isTrue);
    expect(es.matchesFood(milk, 'lech'), isTrue);
    expect(es.matchesFood(milk, 'mlk'), isTrue);
    expect(milk.displayName, '2% Milk');
    expect(
      ar.matchesFood(milk.copyWith(normalizedName: 'Oat Milk'), 'حليب'),
      isFalse,
    );
    final tomatoes = milk.copyWith(normalizedName: 'Roma Tomatoes');
    expect(es.matchesFood(tomatoes, 'tomate'), isTrue);
    expect(ar.matchesFood(tomatoes, 'طما'), isTrue);
    expect(
      es.matchesFood(milk.copyWith(normalizedName: 'Salmon Fillet'), 'salmon'),
      isTrue,
    );
    expect(
      ar.matchesFood(milk.copyWith(normalizedName: 'Tomato Paste'), 'طماطم'),
      isFalse,
    );
  });
  test('selection and saved counts use the current quantity', () async {
    final ar = await AppLocalizations.delegate.load(const Locale('ar'));
    final es = await AppLocalizations.delegate.load(const Locale('es'));
    expect(ar.addCount(2), contains('صنفين'));
    expect(ar.itemsAdded(3), contains('3 أصناف'));
    expect(es.selectedOf(3, 4), '3 de 4 elegidos');
    expect(es.itemsAdded(1), '1 alimento añadido');
  });
  test('unsupported locales use English', () {
    expect(
      basicLocaleListResolution(const [
        Locale('de'),
      ], AppLocalizations.supportedLocales),
      const Locale('en'),
    );
  });
}
