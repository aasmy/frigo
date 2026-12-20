import '../../models/user_preferences.dart';

/// A recipe blueprint the mock generator reconciles against inventory.
class RecipeTemplate {
  const RecipeTemplate({
    required this.id,
    required this.title,
    required this.emoji,
    required this.minutes,
    required this.coreIngredients,
    required this.pantryIngredients,
    required this.steps,
    required this.description,
    this.tags = const [],
    this.diets = const {DietPreference.none},
  });

  final String id;

  final String title;
  final String emoji;

  /// Zero denotes an untimed method. It cannot meet a time limit.
  final int minutes;

  bool fitsTime(int? limit) =>
      limit == null || (minutes > 0 && minutes <= limit);

  /// Ingredients that really define the dish. Missing these hurts the score.
  final List<String> coreIngredients;

  /// Staples we assume most kitchens have; lighter weight when missing.
  final List<String> pantryIngredients;
  final List<String> steps;
  final String description;
  final List<String> tags;
  final Set<DietPreference> diets;

  List<String> get allIngredients => [...coreIngredients, ...pantryIngredients];
}

const List<RecipeTemplate> kRecipeTemplates = [
  RecipeTemplate(
    id: 'local-chicken-avocado-rice-bowl',
    title: 'Chicken Avocado Rice Bowl',
    emoji: '🥑',
    minutes: 22,
    description:
        'Sliced chicken and avocado over warm rice with garlic, onion and lime.',
    coreIngredients: ['chicken breast', 'avocado', 'rice'],
    pantryIngredients: [
      'onion',
      'garlic',
      'olive oil',
      'salt',
      'pepper',
      'lime',
    ],
    tags: ['One bowl'],
    diets: {DietPreference.none, DietPreference.halal},
    steps: [
      'Cook the rice according to the package directions. Cover to keep it warm.',
      'Season and sear the chicken breast. Check the thickest part with a food thermometer for a safe poultry temperature before slicing.',
      'Soften the diced onion and garlic in olive oil.',
      'Top the rice with the onion, garlic, chicken and sliced avocado.',
      'Finish with salt, pepper and a squeeze of lime.',
    ],
  ),
  RecipeTemplate(
    id: 'local-creamy-chicken-pasta',
    title: 'Creamy Chicken Pasta',
    emoji: '🍝',
    minutes: 25,
    description: 'Chicken and pasta tossed in a light garlic and cheese sauce.',
    coreIngredients: ['chicken breast', 'pasta', 'cheese'],
    pantryIngredients: [
      'garlic',
      'onion',
      'olive oil',
      'milk',
      'salt',
      'pepper',
    ],
    tags: ['Comfort', 'Family'],
    diets: {DietPreference.none, DietPreference.halal},
    steps: [
      'Boil the pasta until al dente. Save some cooking water before draining.',
      'Sear the diced chicken with garlic and onion in olive oil. Check the center of the thickest piece with a food thermometer.',
      'Lower the heat. Stir in the milk, then add the grated cheese and stir until smooth.',
      'Toss in the pasta. If the sauce is too thick, loosen it with the reserved pasta water.',
      'Season the sauce with salt and pepper and serve warm.',
    ],
  ),
  RecipeTemplate(
    id: 'local-vegetable-omelette',
    title: 'Vegetable Omelette',
    emoji: '🍳',
    minutes: 12,
    description:
        'A folded omelette with buttery spinach, tomato and melted cheese.',
    coreIngredients: ['eggs', 'spinach', 'cheese'],
    pantryIngredients: ['onion', 'tomatoes', 'butter', 'salt', 'pepper'],
    tags: ['Under 15 min', 'Vegetarian'],
    diets: {
      DietPreference.none,
      DietPreference.vegetarian,
      DietPreference.halal,
      DietPreference.pescatarian,
    },
    steps: [
      'Whisk the eggs with salt and pepper.',
      'Soften the diced onion in butter, then stir in the spinach until it wilts.',
      'Pour in the eggs. Scatter the cheese and diced tomato over the top.',
      'Fold the omelette and cook until the eggs are fully set throughout. Check the center with a food thermometer before serving.',
    ],
  ),
  RecipeTemplate(
    id: 'local-avocado-egg-toast',
    title: 'Avocado Egg Toast',
    emoji: '🥑',
    minutes: 8,
    description:
        'Crisp toast topped with lemony mashed avocado and fried eggs.',
    coreIngredients: ['bread', 'avocado', 'eggs'],
    pantryIngredients: ['salt', 'pepper', 'lemon', 'olive oil'],
    tags: ['Under 15 min', 'Breakfast', 'Vegetarian'],
    diets: {
      DietPreference.none,
      DietPreference.vegetarian,
      DietPreference.halal,
      DietPreference.pescatarian,
    },
    steps: [
      'Toast the bread until crisp.',
      'Mash the avocado with lemon juice, salt and pepper.',
      'Fry the eggs in olive oil until the whites and yolks are firm.',
      'Spread the mashed avocado on the toast and slide the fried eggs on top.',
    ],
  ),
  RecipeTemplate(
    id: 'local-one-pan-chicken-vegetables',
    title: 'One-Pan Chicken & Vegetables',
    emoji: '🍗',
    minutes: 35,
    description:
        'Roast chicken thighs with carrots, onion and garlic, all on one pan.',
    coreIngredients: ['chicken thighs', 'carrots', 'onion'],
    pantryIngredients: ['garlic', 'olive oil', 'salt', 'pepper'],
    tags: ['Hands off', 'Family'],
    diets: {DietPreference.none, DietPreference.halal},
    steps: [
      'Heat the oven to 220°C / 425°F.',
      'On a sheet pan, toss the chopped carrots and onion with olive oil, salt and pepper.',
      'Arrange the chicken thighs between the vegetables and scatter smashed garlic over the pan.',
      'Allow about 30–35 minutes for roasting. Roast until the vegetables are tender. Check the thickest part of each thigh with a food thermometer, away from the bone.',
    ],
  ),
  RecipeTemplate(
    id: 'local-tomato-spinach-pasta',
    title: 'Tomato & Spinach Pasta',
    emoji: '🍅',
    minutes: 20,
    description:
        'Pasta tossed with a garlicky tomato sauce and wilted spinach.',
    coreIngredients: ['pasta', 'tomatoes', 'spinach'],
    pantryIngredients: ['garlic', 'onion', 'olive oil', 'salt', 'pepper'],
    tags: ['Vegetarian', 'Pantry'],
    diets: {
      DietPreference.none,
      DietPreference.vegetarian,
      DietPreference.vegan,
      DietPreference.halal,
      DietPreference.pescatarian,
    },
    steps: [
      'Cook the pasta. Drain it when tender but still firm to the bite.',
      'Soften the onion and garlic in olive oil. Add chopped tomatoes and simmer until they break down into a sauce.',
      'Stir the spinach into the sauce until wilted.',
      'Toss with the pasta and season with salt and pepper.',
    ],
  ),
  RecipeTemplate(
    id: 'local-greek-yogurt-breakfast-bowl',
    title: 'Greek Yogurt Breakfast Bowl',
    emoji: '🥣',
    minutes: 5,
    description:
        'A no-cook breakfast of Greek yogurt, crisp apple and sliced banana.',
    coreIngredients: ['greek yogurt', 'bananas'],
    pantryIngredients: ['apples'],
    tags: ['Under 15 min', 'Breakfast', 'No cook', 'Vegetarian'],
    diets: {
      DietPreference.none,
      DietPreference.vegetarian,
      DietPreference.halal,
      DietPreference.pescatarian,
    },
    steps: [
      'Spoon Greek yogurt into a bowl.',
      'Core the apple and peel the banana. Slice the fruit and arrange it over the yogurt.',
    ],
  ),
  RecipeTemplate(
    id: 'local-salmon-rice-bowl',
    title: 'Salmon Rice Bowl',
    emoji: '🍣',
    minutes: 25,
    description:
        'Pan-seared salmon over rice with garlic spinach and a squeeze of lime.',
    coreIngredients: ['salmon', 'rice', 'spinach'],
    pantryIngredients: ['garlic', 'olive oil', 'salt', 'pepper', 'lime'],
    tags: ['Pescatarian'],
    diets: {DietPreference.none, DietPreference.pescatarian},
    steps: [
      'Cook the rice according to the package directions.',
      'Season the salmon and sear it skin-side down in olive oil. Check the thickest part with a food thermometer or cook until the flesh is opaque and flakes easily with a fork.',
      'Soften the garlic in olive oil in a separate pan. Add the spinach and stir until wilted.',
      'Spoon the rice into a bowl. Add the spinach and salmon, then squeeze lime over the top.',
    ],
  ),
];
