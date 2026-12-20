import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/config/demo_data.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/recipe.dart';
import 'package:pantry_ai/core/models/user_preferences.dart';
import 'package:pantry_ai/core/repositories/recipe_repository.dart';
import 'package:pantry_ai/core/services/ai/ai_service.dart';
import 'package:pantry_ai/core/services/ai/mock_ai_service.dart';
import 'package:pantry_ai/core/services/ai/recipe_templates.dart';
import 'package:pantry_ai/core/services/ocr/mock_ocr_service.dart';
import 'package:pantry_ai/core/services/recipes/recipe_diet.dart';
import 'package:pantry_ai/core/services/recipes/ingredients.dart';

class _Delayed extends MockAiService {
  final result = Completer<List<Recipe>>();
  @override
  Future<List<Recipe>> generateRecipes({
    required List<RecipeRequestItem> inventory,
    List<String> prioritiseNames = const [],
    DietPreference diet = DietPreference.none,
    int? maxMinutes,
    List<String> excludedIngredients = const [],
    List<String> avoidTitles = const [],
  }) => result.future;
}

Recipe _idea(String title, {int minutes = 12}) => Recipe(
  id: title,
  title: title,
  cookingMinutes: minutes,
  ingredients: const [],
  steps: const [],
);

void main() {
  test(
    'manual date priorities never create a date or include stale lots',
    () async {
      final now = DateTime.now();
      for (final (manual, days, expected) in [
        (FreshnessStatus.useSoon, null, true),
        (FreshnessStatus.useSoon, 10, true),
        (FreshnessStatus.fresh, 1, false),
        (FreshnessStatus.frozen, 0, false),
        (null, 2, true),
        (null, 3, false),
        (null, null, false),
      ]) {
        final item = DemoData.inventory().first.copyWith(
          normalizedName: 'Greek yogurt',
          manualStatus: manual,
          storageLocation: StorageLocation.fridge,
          estimatedExpirationDate: null,
          packageDate: days == null ? null : now.add(Duration(days: days)),
        );
        final recipes = await kitchenRecipes(
          inventory: [item],
          prefs: const UserPreferences(),
          service: _Delayed()..result.complete([]),
        ).first;
        final bowl = recipes.singleWhere(
          (r) => r.id == 'local-greek-yogurt-breakfast-bowl',
        );
        expect(
          bowl.useSoonIngredients.isNotEmpty,
          expected,
          reason: '$manual $days',
        );
      }
      const manual = RecipeRequestItem(
        name: 'Rice',
        quantity: null,
        unit: 'g',
        useSoonOverride: true,
      );
      expect(manual.useSoon, isTrue);
      expect(manual.toJson(), {'name': 'Rice'});
      const past = RecipeRequestItem(
        name: 'Rice',
        quantity: null,
        unit: 'g',
        expiresInDays: -1,
      );
      expect(past.useSoon, isFalse);
    },
  );

  test(
    'Spanish and Arabic groceries count for the same local meal and Rescue',
    () async {
      final items = [
        for (final name in [
          'سَبَانِخ',
          'Tomates',
          'معكرونة',
          'Aceite de oliva',
        ])
          DemoData.inventory().first.copyWith(
            normalizedName: name,
            manualStatus: FreshnessStatus.useSoon,
          ),
      ];
      final meals = await kitchenRecipes(
        inventory: items,
        prefs: const UserPreferences(diet: DietPreference.vegan),
        service: _Delayed()..result.complete([]),
      ).first;
      final recipe = meals.single;
      expect(
        recipe.useSoonIngredients.map((i) => i.name),
        unorderedEquals(['Spinach', 'Tomatoes', 'Pasta', 'Olive Oil']),
      );
      expect(rescueMatches(recipe, items), items);
      expect(ingredientKey('Salmón'), ingredientKey('سلمون'));
    },
  );
  test(
    'sample receipt supplies milk and tomatoes to meals and Rescue',
    () async {
      final ocr = MockOcrService(latency: Duration.zero)..useSample(0);
      final read = await MockAiService(
        latency: Duration.zero,
      ).parseReceipt(ocrText: (await ocr.extractText()).rawText);
      final meals = MockAiService.localRecipes(
        inventory: [
          for (final item in read.receipt.items.where((i) => i.isFood))
            RecipeRequestItem(
              name: item.normalizedName,
              quantity: item.quantity,
              unit: item.unit,
            ),
        ],
        prioritiseNames: ['Roma Tomatoes', '2% Milk'],
      );
      for (final (id, ingredient) in [
        ('local-creamy-chicken-pasta', 'Milk'),
        ('local-vegetable-omelette', 'Tomatoes'),
      ]) {
        final dish = meals.singleWhere((r) => r.id == id);
        expect(
          dish.useSoonIngredients.map((i) => i.name),
          contains(ingredient),
        );
      }
    },
  );

  test('specific grocery varieties supply the base food in one direction', () {
    final fresh = recipeStock(['fresh tuna', 'tuna steak', 'black beans']);
    expect(fresh, isNot(contains('canned tuna')));
    expect(fresh, isNot(contains('canned black beans')));
    expect(
      recipeStock(['tinned tuna', 'tinned black beans', 'tortilla']),
      containsAll(['canned tuna', 'canned black beans', 'tortillas']),
    );
    expect(containsExcludedIngredient('canned tuna', ['fish']), isTrue);
    expect(containsExcludedIngredient('salmon fillet', ['fish']), isTrue);
    expect(
      recipeStock([
        'Whole Wheat Bread',
        'Salmon Fillet',
        'حليب كامل الدسم',
        'Tomates Roma',
      ]),
      containsAll(['bread', 'salmon', 'milk', 'tomatoes']),
    );
    expect(
      recipeStock(['Bread', 'Milk', 'Salmon', 'Tomatoes']),
      isNot(contains(recipeFoodKey('Roma tomatoes'))),
    );
    final substitutes = recipeStock([
      'Rice Milk',
      'Almond Milk',
      'Tomato Sauce',
      'Tomato Paste',
      'Crushed Tomatoes',
      'Salmon Spread',
      'Bread crumbs',
    ]);
    for (final name in ['milk', 'rice', 'tomatoes', 'salmon', 'bread']) {
      expect(substitutes, isNot(contains(name)));
    }
  });

  test('pasta shapes and rice varieties only supply broader recipes', () {
    final pantry = recipeStock(['Penne pasta', 'Espaguetis', 'Arborio']);
    expect(
      pantry,
      containsAll(['penne', 'pasta', 'spaghetti', 'arborio rice', 'rice']),
    );
    for (final item in [
      'Rice',
      'white rice',
      'jasmine rice',
      'brown rice',
      'basmati rice',
    ]) {
      expect(recipeStock([item]), contains('rice'));
      expect(recipeStock([item]), isNot(contains('arborio rice')));
    }
    expect(recipeStock(['penne', 'pasta']), isNot(contains('spaghetti')));
    expect(recipeFoodKey('organic spaghetti pasta'), 'spaghetti');
    expect(shoppingKey('vegetable stock'), 'vegetable stock');
    expect(recipeStock(['vegetable stock']), contains('vegetable broth'));
    expect(recipeFoodKey('chicken stock'), isNot('vegetable broth'));
    expect(containsExcludedIngredient('Spaghetti', ['pasta']), isTrue);
    expect(containsExcludedIngredient('Arborio', ['rice']), isTrue);
  });

  test('different foods and cuts never supply a recipe by substring', () {
    final stock = recipeStock([
      'Eggplant',
      'Rice vinegar',
      'Buttermilk',
      'صدور الدجاج',
      'Pineapple',
      'Red pepper',
      '',
    ]);
    expect(stock, contains('chicken breast'));
    expect(stock, contains('chicken'));
    for (final name in [
      'eggs',
      'rice',
      'milk',
      'butter',
      'apples',
      'pepper',
      'chicken thighs',
      '',
    ]) {
      expect(stock, isNot(contains(name)));
    }
  });
  test('vegetarian tab agrees with every built-in diet selection', () {
    for (final t in kRecipeTemplates) {
      final recipe = Recipe(
        id: t.id,
        title: t.title,
        cookingMinutes: t.minutes,
        tags: t.tags,
        ingredients: [
          for (final name in t.allIngredients) RecipeIngredient(name: name),
        ],
        steps: t.steps,
      );
      expect(
        RecipeDiet.matchesVegetarianFilter(recipe),
        t.diets.contains(DietPreference.vegetarian),
        reason: t.title,
      );
    }
  });
  test(
    'vegetarian filter accepts vegan tags and rejects conflicting ingredients',
    () {
      bool matches(String tag, String food) =>
          RecipeDiet.matchesVegetarianFilter(
            Recipe(
              id: 'a',
              title: 'Bowl',
              cookingMinutes: 10,
              tags: [tag],
              ingredients: [RecipeIngredient(name: food)],
              steps: const [],
            ),
          );
      expect(matches(' Vegan ', 'Rice'), isTrue);
      expect(matches('Non-vegetarian', 'Rice'), isFalse);
      expect(matches('Vegetarian', 'Salmon'), isFalse);
    },
  );

  test(
    'turkey and seafood dishes respect the selected diet across languages',
    () {
      for (final dish in ['Pavo asado', 'ديك رومي', 'صدر الديك الرومي']) {
        for (final diet in [
          DietPreference.vegetarian,
          DietPreference.vegan,
          DietPreference.pescatarian,
        ]) {
          expect(RecipeDiet.allows(dish, diet: diet), isFalse, reason: dish);
        }
      }
      for (final dish in [
        'Seafood pasta',
        'Sopa de mariscos',
        'مأكولات بحرية',
      ]) {
        expect(
          RecipeDiet.allows(dish, diet: DietPreference.vegetarian),
          isFalse,
        );
        expect(RecipeDiet.allows(dish, diet: DietPreference.vegan), isFalse);
        expect(
          RecipeDiet.allows(dish, diet: DietPreference.pescatarian),
          isTrue,
        );
        expect(
          RecipeDiet.allows(
            dish,
            diet: DietPreference.none,
            exclude: ['marisco'],
          ),
          isFalse,
        );
      }
      expect(
        RecipeDiet.allows(
          'Pavo asado',
          diet: DietPreference.none,
          exclude: ['ديك رومي'],
        ),
        isFalse,
      );
    },
  );

  test('minced vegetables do not hide another ingredient or an exclusion', () {
    for (final dish in [
      'Minced garlic',
      'Minced fresh ginger',
      'Minced onions',
    ]) {
      expect(RecipeDiet.allows(dish, diet: DietPreference.vegan), isTrue);
    }
    for (final dish in [
      'Minced garlic and lamb',
      'Mince, garlic',
      'Minced pork',
      'Minced meat',
    ]) {
      expect(RecipeDiet.allows(dish, diet: DietPreference.vegetarian), isFalse);
    }
    expect(
      RecipeDiet.allows(
        'Minced garlic',
        diet: DietPreference.vegan,
        exclude: ['ajo'],
      ),
      isFalse,
    );
  });

  test('a fish steak is still fish and does not permit a second steak', () {
    for (final dish in ['Tuna steak', 'Salmon steaks', 'Halibut steak']) {
      expect(RecipeDiet.allows(dish, diet: DietPreference.pescatarian), isTrue);
      expect(RecipeDiet.allows(dish, diet: DietPreference.vegetarian), isFalse);
    }
    for (final dish in [
      'Tuna, steak',
      'Salmon steak with beef',
      'Tuna steak and steak',
    ]) {
      expect(
        RecipeDiet.allows(dish, diet: DietPreference.pescatarian),
        isFalse,
      );
    }
  });

  test('vegan meals allow named plant spreads but still check dairy', () {
    for (final name in [
      'Peanut butter',
      'Almond-butter toast',
      'Mantequilla de maní',
      'زبدة الفول السوداني',
      'زبدة اللوز',
    ]) {
      expect(
        RecipeDiet.allows(name, diet: DietPreference.vegan),
        isTrue,
        reason: name,
      );
    }
    for (final name in [
      'Peanut, butter',
      'Peanut butter with honey',
      'Almond butter and butter',
      'Peanut buttermilk',
      'Mantequilla de almendras y leche',
      'زبدة الفول السوداني مع حليب',
    ]) {
      expect(
        RecipeDiet.allows(name, diet: DietPreference.vegan),
        isFalse,
        reason: name,
      );
    }
    for (final excluded in [
      'peanut butter',
      'peanuts',
      'maní',
      'الفول السوداني',
    ]) {
      expect(
        RecipeDiet.allows(
          'Peanut butter toast',
          diet: DietPreference.vegan,
          exclude: [excluded],
        ),
        isFalse,
      );
    }
  });

  test('vegan filtering skips only complete plant drink phrases', () {
    for (final name in [
      'Oat milk',
      'Soymilk',
      'Canned coconut milk',
      'Leche de coco',
      'حليب اللوز',
      'Champiñones',
    ]) {
      expect(
        RecipeDiet.allows(name, diet: DietPreference.vegan),
        isTrue,
        reason: name,
      );
    }
    for (final name in [
      'Oat milk and milk',
      'Oat, milk',
      'Oat milk with eggs',
      'leche de coco y queso',
      'حليب اللوز مع البيض',
      'Milk chocolate',
    ]) {
      expect(
        RecipeDiet.allows(name, diet: DietPreference.vegan),
        isFalse,
        reason: name,
      );
    }
    expect(
      RecipeDiet.allows(
        'Oat milk',
        diet: DietPreference.vegan,
        exclude: ['oat milk'],
      ),
      isFalse,
    );
    expect(
      RecipeDiet.allows(
        'Almond milk',
        diet: DietPreference.vegan,
        exclude: ['لوز'],
      ),
      isFalse,
    );
  });

  test(
    'diet checks recognize translated ingredients in a longer meal name',
    () {
      for (final meat in [
        'Ground meat',
        'Arroz con carne molida',
        'لحم بقري',
        'صدور الدجاج',
      ]) {
        for (final diet in [
          DietPreference.vegan,
          DietPreference.vegetarian,
          DietPreference.pescatarian,
        ]) {
          expect(RecipeDiet.allows(meat, diet: diet), isFalse, reason: meat);
        }
      }
      for (final seafood in [
        'Pescado',
        'Filete de atún',
        'أرز مع سمك السلمون',
      ]) {
        expect(
          RecipeDiet.allows(seafood, diet: DietPreference.vegetarian),
          isFalse,
        );
        expect(
          RecipeDiet.allows(seafood, diet: DietPreference.pescatarian),
          isTrue,
        );
      }
      expect(
        RecipeDiet.allows('Carne de cerdo', diet: DietPreference.halal),
        isFalse,
      );
      expect(
        RecipeDiet.allows('لحم خنزير', diet: DietPreference.halal),
        isFalse,
      );
      expect(RecipeDiet.allows('أرز أبيض', diet: DietPreference.vegan), isTrue);
    },
  );

  test('vegan meals and exclusions catch translated honey and mayonnaise', () {
    for (final (name, dish) in [
      ('عسل', 'Tostada con miel'),
      ('miel', 'شوفان بالعسل'),
      ('honey', 'اللوز والعسل'),
      ('mayonnaise', 'Papas con mayonesa'),
      ('مايونيز', 'Salsa de mahonesa'),
      ('mayonesa', 'بطاطس بالمايونيز'),
    ]) {
      expect(
        RecipeDiet.allows(dish, diet: DietPreference.vegan),
        isFalse,
        reason: dish,
      );
      expect(
        RecipeDiet.allows(dish, diet: DietPreference.vegetarian),
        isTrue,
        reason: dish,
      );
      expect(
        RecipeDiet.allows(dish, diet: DietPreference.none, exclude: [name]),
        isFalse,
        reason: name,
      );
    }
    for (final name in ['Lentejas', 'سلطة', 'Jarabe de arce']) {
      expect(
        RecipeDiet.allows(name, diet: DietPreference.vegan),
        isTrue,
        reason: name,
      );
    }
  });

  test('halal checks match wine and beer in translated dishes', () {
    for (final dish in [
      'Pollo al vino blanco',
      'Salsa de cerveza negra',
      'صلصة النَّبيذ الأحمر',
      'دجاج بالجعة',
      'بيرة',
      'لحم بالبيرة',
    ]) {
      expect(
        RecipeDiet.allows(dish, diet: DietPreference.halal),
        isFalse,
        reason: dish,
      );
      expect(RecipeDiet.allows(dish, diet: DietPreference.none), isTrue);
      expect(
        RecipeDiet.allows(
          dish,
          diet: DietPreference.none,
          exclude: ['wine', 'beer'],
        ),
        isFalse,
        reason: dish,
      );
    }
    for (final dish in [
      'Aceite de oliva virgen',
      'Pepino y cebolla',
      'فطيرة كبيرة',
    ]) {
      expect(
        RecipeDiet.allows(dish, diet: DietPreference.halal),
        isTrue,
        reason: dish,
      );
    }
    expect(
      RecipeDiet.allows(
        'Red wine',
        diet: DietPreference.none,
        exclude: ['vino'],
      ),
      isFalse,
    );
    expect(
      RecipeDiet.allows(
        'Cervezas',
        diet: DietPreference.none,
        exclude: ['جعة'],
      ),
      isFalse,
    );
  });

  test('an incidental diet keyword never hides a second ingredient', () {
    for (final (diet, allowed, other) in [
      (DietPreference.vegetarian, 'Graham crackers', 'ham'),
      (DietPreference.halal, 'Toasted breadcrumbs', 'rum'),
      (DietPreference.halal, 'Apple crumble', 'rum sauce'),
      (DietPreference.halal, 'Vegetales con arroz', 'ale'),
      (DietPreference.vegan, 'Veggie pasta', 'egg noodles'),
      (DietPreference.vegan, 'Honeydew melon', 'honey'),
      (DietPreference.vegetarian, 'Crab apples', 'crab'),
    ]) {
      expect(RecipeDiet.allows(allowed, diet: diet), isTrue, reason: allowed);
      expect(
        RecipeDiet.allows('$allowed, $other', diet: diet),
        isFalse,
        reason: other,
      );
      expect(
        RecipeDiet.allows(allowed, diet: diet, exclude: [allowed]),
        isFalse,
      );
    }
  });

  test('goat dairy counts as dairy while goat meat stays excluded', () {
    for (final dish in ['Goat cheese', 'Goat’s milk', "Goat's yoghurt"]) {
      expect(RecipeDiet.allows(dish, diet: DietPreference.vegetarian), isTrue);
      expect(RecipeDiet.allows(dish, diet: DietPreference.vegan), isFalse);
      expect(
        RecipeDiet.allows(
          '$dish, roast goat',
          diet: DietPreference.pescatarian,
        ),
        isFalse,
      );
    }
    expect(
      RecipeDiet.allows('Goat, cheese', diet: DietPreference.vegetarian),
      isFalse,
    );
  });

  test('produce alone does not imply meat, eggs or alcohol', () {
    const salad = 'Kale, eggplants, champignons and red kidney beans';
    for (final diet in DietPreference.values) {
      expect(RecipeDiet.allows(salad, diet: diet), isTrue, reason: diet.name);
      for (final exclusion in ['باذنجان', 'col rizada', 'champignons']) {
        expect(
          RecipeDiet.allows(salad, diet: diet, exclude: [exclusion]),
          isFalse,
        );
      }
    }
  });

  test('produce never masks other ingredients in a dish', () {
    for (final (diet, recipe) in [
      (DietPreference.halal, 'Kale with pale ale'),
      (DietPreference.halal, 'Champignons with smoked ham'),
      (DietPreference.vegan, 'Fried eggplant and eggs'),
      (DietPreference.vegan, 'Eggplant eggnog'),
      (DietPreference.vegetarian, 'Shellfish with kale'),
      (DietPreference.vegetarian, 'Kidney beans with beef kidney'),
      (DietPreference.pescatarian, 'Kale and hamburgers'),
    ]) {
      expect(RecipeDiet.allows(recipe, diet: diet), isFalse, reason: recipe);
    }
  });

  test('two ingredients never become one vegetable across a list boundary', () {
    bool matches(List<String> ingredients) =>
        RecipeDiet.matchesVegetarianFilter(
          Recipe(
            id: 'a',
            title: 'Stew',
            cookingMinutes: 30,
            tags: const ['Vegetarian'],
            ingredients: [
              for (final name in ingredients) RecipeIngredient(name: name),
            ],
            steps: const [],
          ),
        );
    expect(matches(['Kidney beans']), isTrue);
    expect(matches(['Kidney', 'Beans']), isFalse);
  });

  test('every built-in diet label agrees with the recipe filter', () {
    for (final recipe in kRecipeTemplates) {
      final text = [
        recipe.title,
        ...recipe.tags,
        ...recipe.allIngredients,
      ].join(' ');
      for (final diet in recipe.diets) {
        expect(
          RecipeDiet.allows(text, diet: diet),
          isTrue,
          reason: '${recipe.title} • ${diet.name}',
        );
      }
    }
  });

  test(
    'vegan kitchens can make the local tomato pasta without dairy',
    () async {
      final meals = await kitchenRecipes(
        inventory: [
          DemoData.inventory().first.copyWith(
            normalizedName: 'Spinach',
            manualStatus: FreshnessStatus.fresh,
          ),
        ],
        prefs: const UserPreferences(
          diet: DietPreference.vegan,
          excludedIngredients: ['cheese'],
        ),
        service: _Delayed()..result.complete([]),
      ).first;
      final pasta = meals.singleWhere(
        (m) => m.id == 'local-tomato-spinach-pasta',
      );
      expect(pasta.steps.join(' '), isNot(contains('cheese')));
      expect(pasta.ingredients.map((i) => i.name), isNot(contains('Cheese')));
    },
  );

  test('rescue uses current lots and whole ingredient words', () {
    final original = DemoData.inventory().first;
    final spinach = original.copyWith(
      normalizedName: 'Baby Spinach',
      manualStatus: FreshnessStatus.useSoon,
    );
    final eggs = original.copyWith(
      normalizedName: 'Eggs',
      manualStatus: FreshnessStatus.useSoon,
    );
    const dish = Recipe(
      id: 'x',
      title: 'Vegetables',
      cookingMinutes: 10,
      ingredients: [
        RecipeIngredient(name: 'Spinach', available: true),
        RecipeIngredient(name: 'Eggplant', available: true),
      ],
      steps: [],
    );
    expect(
      rescueMatches(dish, [
        spinach,
        eggs,
        spinach.copyWith(manualStatus: FreshnessStatus.expired),
        spinach.copyWith(manualStatus: FreshnessStatus.frozen),
      ]),
      [spinach],
    );
  });
  test(
    'local meals appear first and remain in place after filtered results',
    () async {
      final service = _Delayed();
      final meals = StreamIterator(
        kitchenRecipes(
          inventory: DemoData.inventory(),
          prefs: const UserPreferences(
            maxCookingTime: MaxCookingTime.under30,
            excludedIngredients: ['peanuts'],
          ),
          service: service,
        ),
      );
      expect(await meals.moveNext(), isTrue);
      final local = meals.current;
      expect(local, isNotEmpty);
      expect(service.result.isCompleted, isFalse);
      service.result.complete([
        _idea('  ${local.first.title.toLowerCase()}  '),
        _idea('Peanuts'),
        _idea('Slow', minutes: 50),
        _idea('New bowl'),
      ]);
      expect(await meals.moveNext(), isTrue);
      expect(meals.current.take(local.length), orderedEquals(local));
      expect(meals.current.length, local.length + 1);
      expect(meals.current.last.title, 'New bowl');
      expect(await meals.moveNext(), isFalse);
    },
  );
  test('an outage keeps the local meals usable', () async {
    final service = _Delayed();
    final meals = StreamIterator(
      kitchenRecipes(
        inventory: DemoData.inventory(),
        prefs: const UserPreferences(),
        service: service,
      ),
    );
    expect(await meals.moveNext(), isTrue);
    final waiting = meals.moveNext();
    await Future<void>.delayed(Duration.zero);
    service.result.completeError(const AiException('Offline'));
    expect(await waiting, isFalse);
  });
  test('past-estimate food alone does not trigger meal ideas', () async {
    final expired = DemoData.inventory().first.copyWith(
      manualStatus: FreshnessStatus.expired,
    );
    final ideas = await kitchenRecipes(
      inventory: [expired],
      prefs: const UserPreferences(),
      service: _Delayed(),
    ).single;
    expect(ideas, isEmpty);
  });
}
