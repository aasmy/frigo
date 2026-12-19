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

  static bool matchesVegetarianFilter(Recipe recipe) {
    final labelled = recipe.tags.any(
      (tag) => const {'vegetarian', 'vegan'}.contains(tag.trim().toLowerCase()),
    );
    return labelled &&
        allows(
          [recipe.title, ...recipe.ingredients.map((i) => i.name)].join(' '),
          diet: DietPreference.vegetarian,
        );
  }

  /// [haystack] should be title + category + all ingredient names, lower-cased.
  static bool allows(
    String haystack, {
    required DietPreference diet,
    List<String> exclude = const [],
  }) {
    final h = haystack.toLowerCase();
    if (containsExcludedIngredient(h, exclude)) return false;
    bool any(List<String> words) => words.any(h.contains);

    return switch (diet) {
      DietPreference.none => true,
      DietPreference.halal => !any(_nonHalal),
      DietPreference.pescatarian => !any(_landMeat),
      DietPreference.vegetarian => !any(_landMeat) && !any(_seafood),
      DietPreference.vegan =>
        !any(_landMeat) && !any(_seafood) && !any(_animalProduce),
    };
  }
}
