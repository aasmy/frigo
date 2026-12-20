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
  final int minutes;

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
        'Seared chicken and ripe avocado over rice with a squeeze of lime.',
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
      'Cook the rice and set aside.',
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
    description:
        'Weeknight pasta that leans on chicken and whatever cheese you have.',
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
      'Add milk and grated cheese, stir into a light sauce.',
      'Toss in the pasta, loosening with pasta water as needed.',
      'Season and serve.',
    ],
  ),
  RecipeTemplate(
    id: 'local-vegetable-omelette',
    title: 'Vegetable Omelette',
    emoji: '🍳',
    minutes: 12,
    description: 'An omelette with spinach, diced tomato and melted cheese.',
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
      'Wilt spinach and onion in butter.',
      'Pour in the eggs, scatter cheese and diced tomato.',
      'Fold the omelette and cook until the eggs are fully set throughout. Check the center with a food thermometer before serving.',
    ],
  ),
  RecipeTemplate(
    id: 'local-avocado-egg-toast',
    title: 'Avocado Egg Toast',
    emoji: '🥑',
    minutes: 8,
    description: 'The classic — good for very ripe avocados.',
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
      'Toast the bread.',
      'Mash avocado with lemon, salt and pepper.',
      'Fry the eggs in olive oil until the whites and yolks are firm.',
      'Spread avocado on toast, top with egg.',
    ],
  ),
  RecipeTemplate(
    id: 'local-one-pan-chicken-vegetables',
    title: 'One-Pan Chicken & Vegetables',
    emoji: '🍗',
    minutes: 35,
    description:
        'Sheet-pan dinner that flexes around whatever vegetables need using.',
    coreIngredients: ['chicken thighs', 'carrots', 'onion'],
    pantryIngredients: ['garlic', 'olive oil', 'salt', 'pepper'],
    tags: ['Hands off', 'Family'],
    diets: {DietPreference.none, DietPreference.halal},
    steps: [
      'Heat the oven to 220°C / 425°F.',
      'Toss chopped carrots and onion with olive oil, salt and pepper.',
      'Nestle in the chicken thighs, scatter smashed garlic.',
      'Allow about 30–35 minutes for roasting. Roast until the vegetables are tender. Check the thickest part of each thigh with a food thermometer, away from the bone.',
    ],
  ),
  RecipeTemplate(
    id: 'local-tomato-spinach-pasta',
    title: 'Tomato & Spinach Pasta',
    emoji: '🍅',
    minutes: 20,
    description: 'Meatless pasta built on crushed tomatoes and greens.',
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
      'Cook the pasta.',
      'Simmer garlic and onion in olive oil, add tomatoes.',
      'Stir spinach through until wilted.',
      'Toss with the pasta and season with salt and pepper.',
    ],
  ),
  RecipeTemplate(
    id: 'local-greek-yogurt-breakfast-bowl',
    title: 'Greek Yogurt Breakfast Bowl',
    emoji: '🥣',
    minutes: 5,
    description: 'Top Greek yogurt with sliced apple and banana.',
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
      'Top with sliced banana and apple.',
    ],
  ),
  RecipeTemplate(
    id: 'local-salmon-rice-bowl',
    title: 'Salmon Rice Bowl',
    emoji: '🍣',
    minutes: 25,
    description: 'Quick seared salmon over rice with a fridge-vegetable pile.',
    coreIngredients: ['salmon', 'rice', 'spinach'],
    pantryIngredients: ['garlic', 'olive oil', 'salt', 'pepper', 'lime'],
    tags: ['Pescatarian'],
    diets: {DietPreference.none, DietPreference.pescatarian},
    steps: [
      'Cook the rice.',
      'Season the salmon and sear it skin-side down in olive oil. Check the thickest part with a food thermometer or cook until the flesh is opaque and flakes easily with a fork.',
      'Wilt spinach with garlic.',
      'Plate rice, greens and salmon; finish with lime.',
    ],
  ),
];
