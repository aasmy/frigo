import '../core/models/recipe.dart';
import '../core/services/recipes/recipe_steps.dart';
import 'strings.dart';

extension RecipeLabels on AppLocalizations {
  // Let the line wrap between the two counts, keeping each count with its label.
  String groupedIngredientCounts(int have, int need) => ingredientCounts(
    have,
    need,
  ).replaceAllMapped(RegExp(r'([^,، ]) '), (part) => '${part[1]}\u00a0');

  String coverSummary(Recipe recipe) => [
    shortMinutes(recipe.cookingMinutes),
    // Only show reviewed labels, including on older saved recipes.
    ...recipe.tags
        .where((tag) => tag != 'Under 15 min')
        .map(_recipeTag)
        .whereType<String>()
        .take(2),
  ].join('   ·   ');

  // Fixed FoodSafety.gov reference values for the matching cooking step.
  // https://www.foodsafety.gov/food-safety-charts/safe-minimum-internal-temperatures
  // Keep these out of chat, generated recipes and imported instructions.
  String methodStep(Recipe recipe, int index, String instruction) {
    final temperature = switch ((recipe.id, index)) {
      ('local-chicken-avocado-rice-bowl', 1) ||
      ('local-creamy-chicken-pasta', 1) ||
      ('local-one-pan-chicken-vegetables', 3) => '74°C\u00a0/\u00a0165°F',
      ('local-vegetable-omelette', 3) => '71°C\u00a0/\u00a0160°F',
      ('local-salmon-rice-bowl', 1) => '63°C\u00a0/\u00a0145°F',
      _ => null,
    };
    final step = recipeText(instruction);
    if (temperature == null) return step;
    return '$step\n$minimumInternal · \u2066$temperature\u2069';
  }

  String descriptionFor(Recipe recipe) => switch (recipe.id) {
    'local-chicken-avocado-rice-bowl' => chickenRiceDescription,
    'local-creamy-chicken-pasta' => chickenPastaDescription,
    'local-vegetable-omelette' => vegetableOmeletteDescription,
    'local-avocado-egg-toast' => avocadoToastDescription,
    'local-one-pan-chicken-vegetables' => roastChickenDescription,
    'local-tomato-spinach-pasta' => tomatoPastaDescription,
    'local-greek-yogurt-breakfast-bowl' => yogurtBowlDescription,
    'local-salmon-rice-bowl' => salmonRiceDescription,
    _ => recipe.description,
  };

  List<String> stepsFor(Recipe recipe) => switch (recipe.id) {
    'local-chicken-avocado-rice-bowl' => [
      chickenRiceStep1,
      chickenRiceStep2,
      chickenRiceStep3,
      chickenRiceStep4,
      chickenRiceStep5,
    ],
    'local-creamy-chicken-pasta' => [
      chickenPastaStep1,
      chickenPastaStep2,
      chickenPastaStep3,
      chickenPastaStep4,
      chickenPastaStep5,
    ],
    'local-vegetable-omelette' => [
      vegetableOmeletteStep1,
      vegetableOmeletteStep2,
      vegetableOmeletteStep3,
      vegetableOmeletteStep4,
    ],
    'local-avocado-egg-toast' => [
      avocadoToastStep1,
      avocadoToastStep2,
      avocadoToastStep3,
      avocadoToastStep4,
    ],
    'local-one-pan-chicken-vegetables' => [
      roastChickenStep1,
      roastChickenStep2,
      roastChickenStep3,
      roastChickenStep4,
    ],
    'local-tomato-spinach-pasta' => [
      tomatoPastaStep1,
      tomatoPastaStep2,
      tomatoPastaStep3,
      tomatoPastaStep4,
    ],
    'local-greek-yogurt-breakfast-bowl' => [yogurtBowlStep1, yogurtBowlStep2],
    'local-salmon-rice-bowl' => [
      salmonRiceStep1,
      salmonRiceStep2,
      salmonRiceStep3,
      salmonRiceStep4,
    ],
    _ => recipeSteps(recipe.steps),
  };

  String ingredientFor(Recipe recipe, String name) =>
      recipe.id.startsWith('local-') ? ingredientName(name) : name;

  String? _recipeTag(String tag) => switch (tag) {
    'One bowl' => oneBowl,
    'Comfort' => comfortFood,
    'Family' => familyDish,
    'Under 15 min' => underFifteen,
    'Breakfast' => breakfastDish,
    'Hands off' => handsOff,
    'Pantry' => pantryDish,
    'No cook' => noCook,
    'Vegetarian' => vegetarian,
    'Pescatarian' => pescatarian,
    _ => null,
  };
}
