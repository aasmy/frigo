import '../../models/recipe.dart';
import '../../models/user_preferences.dart';
import 'ingredients.dart';

/// Shared dietary checks for the recipe lists.
class RecipeDiet {
  const RecipeDiet._();

  static const _landMeat = [
    'pork',
    'bacon',
    'ham',
    'gammon',
    'prosciutto',
    'pancetta',
    'lardon',
    'salami',
    'pepperoni',
    'chorizo',
    'sausage',
    'chicken',
    'beef',
    'steak',
    'mince',
    'meatball',
    'lamb',
    'mutton',
    'veal',
    'goat',
    'turkey',
    'duck',
    'venison',
    'rabbit',
    'liver',
    'kidney',
    'oxtail',
    'brisket',
  ];

  static const _seafood = [
    'fish',
    'salmon',
    'tuna',
    'cod',
    'haddock',
    'halibut',
    'tilapia',
    'pollock',
    'trout',
    'mackerel',
    'sardine',
    'anchov',
    'prawn',
    'shrimp',
    'crab',
    'lobster',
    'mussel',
    'clam',
    'oyster',
    'scallop',
    'squid',
    'octopus',
    'calamari',
    'caviar',
    'roe',
  ];

  static const _animalProduce = [
    'milk',
    'cheese',
    'butter',
    'cream',
    'yogurt',
    'yoghurt',
    'egg',
    'honey',
    'ghee',
    'mayonnaise',
    'gelatin',
    'gelatine',
    'lard',
    'custard',
    'parmesan',
    'mozzarella',
    'ricotta',
    'feta',
    'paneer',
    'buttermilk',
    'whey',
    'casein',
  ];

  static const _nonHalal = [
    'pork', 'bacon', 'ham', 'gammon', 'lard', 'prosciutto', 'pancetta',
    'chorizo', 'pepperoni', 'salami', 'gelatin', 'gelatine',
    // alcohol
    'wine', 'beer', 'rum', 'brandy', 'sherry', 'vodka', 'whisky', 'whiskey',
    'bourbon', 'marsala', 'cognac', 'liqueur', 'vermouth', 'sake', 'mirin',
    'ale', 'lager', 'prosecco', 'champagne', 'kahlua', 'amaretto', 'cointreau',
    'triple sec', 'grand marnier', 'kirsch', 'schnapps', 'baileys',
  ];

  // Skip only complete food names that contain an unrelated diet keyword.
  // Compound foods such as eggnog, hamburgers and shellfish still count.
  static final _incidentalMatches = RegExp(
    r'\b(?:eggplants?|kale|champignons?|champiñ[oó]n(?:es)?|kidney[ -]beans?|'
    r'graham|veggies?|vegetales?|(?:bread)?crumbs?|crumbles?|crumbled|crab[ -]?apples?|honeydew)\b',
  );

  // Keep the dairy term for vegan checks, but don't count it as goat meat.
  static final _goatDairy = RegExp(
    r"\bgoat(?:['’]s)?[ -](milk|cheese|yogh?urt|butter)\b",
  );

  // Keep both the ingredient and any other meat in the dish visible.
  // Never join words from different ingredients across a comma.
  static final _mincedVegetable = RegExp(
    r'\bminced(?=\s+(?:fresh\s+)?(?:garlic|ginger|onions?|shallots?|chill?i(?:s|es)?|peppers?|herbs?|parsley)\b)',
  );
  static final _fishSteak = RegExp(
    r'\b(tuna|salmon|swordfish|fish|cod|halibut)[ -]steaks?\b',
  );

  static final _plantSpread = RegExp(
    r'(?<![\p{L}\p{N}])(?:'
    r'(?:peanut|almond|cashew|sunflower seed)[ -]butter|'
    r'mantequilla de (?:cacahuetes?|mani|cacahuates?|almendras|anacardos)|'
    r'زبدة (?:الفول السوداني|فول سوداني|اللوز|الكاجو)'
    r')(?![\p{L}\p{N}])',
    unicode: true,
  );

  static bool matchesVegetarianFilter(Recipe recipe) {
    final labelled = recipe.tags.any(
      (tag) => const {'vegetarian', 'vegan'}.contains(tag.trim().toLowerCase()),
    );
    return labelled && allowsRecipe(recipe, diet: DietPreference.vegetarian);
  }

  static bool allowsRecipe(
    Recipe recipe, {
    required DietPreference diet,
    List<String> exclude = const [],
  }) {
    // Separate fields so "kidney" followed by "beans" stays two ingredients.
    final text = [
      recipe.title,
      ...recipe.tags,
      ...recipe.ingredients.map((i) => i.name),
    ].join(', ');
    return allows(text, diet: diet, exclude: exclude);
  }

  static bool allows(
    String haystack, {
    required DietPreference diet,
    List<String> exclude = const [],
  }) {
    if (containsExcludedIngredient(haystack, exclude)) return false;
    if (diet == DietPreference.none) return true;
    final text = diet == DietPreference.vegan
        ? withoutPlantDrinks(haystack).replaceAll(_plantSpread, ',')
        : haystack.toLowerCase();
    final food = text
        .replaceAll(_incidentalMatches, ' ')
        .replaceAllMapped(_goatDairy, (match) => match[1]!)
        .replaceAll(_mincedVegetable, ' ')
        .replaceAllMapped(_fishSteak, (match) => match[1]!);
    bool any(List<String> words, List<String> translated) =>
        words.any(food.contains) ||
        containsExcludedIngredient(food, translated);

    if (diet == DietPreference.halal) {
      return !any(_nonHalal, const [
        'pork',
        'ground pork',
        'cerdo',
        'jamón',
        'wine',
        'beer',
        'خنزير',
      ]);
    }
    if (any(_landMeat, const [
      'meat',
      'beef',
      'veal',
      'pork',
      'lamb',
      'chicken',
      'chicken thighs',
      'chicken breast',
      'turkey',
      'ground meat',
      'ground beef',
      'ground chicken',
      'ground turkey',
      'ground lamb',
      'ground pork',
      'beef steak',
      'veal steak',
    ])) {
      return false;
    }
    if (diet == DietPreference.pescatarian) return true;
    if (any(_seafood, const [
      'seafood',
      'fish',
      'salmon',
      'tuna',
      'cod',
      'shrimp',
    ])) {
      return false;
    }
    return diet != DietPreference.vegan ||
        !any(_animalProduce, const [
          'milk',
          'butter',
          'cheese',
          'eggs',
          'yogurt',
          'greek yogurt',
          'honey',
          'mayonnaise',
        ]);
  }
}
