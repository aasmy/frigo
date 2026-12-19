import '../core/models/recipe.dart';
import 'strings.dart';

extension RecipeLabels on AppLocalizations {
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
    _ => recipe.steps,
  };

  String ingredientFor(Recipe recipe, String name) =>
      recipe.id.startsWith('local-') ? _ingredientName(name) : name;

  String _ingredientName(String name) => switch (name.toLowerCase()) {
    'chicken breast' => foodChickenBreast,
    'avocado' => foodAvocado,
    'rice' => foodRice,
    'onion' => foodOnion,
    'garlic' => foodGarlic,
    'olive oil' => foodOliveOil,
    'salt' => foodSalt,
    'pepper' => foodPepper,
    'lime' => foodLime,
    'pasta' => foodPasta,
    'cheese' => foodCheese,
    'milk' => foodMilk,
    'eggs' => foodEggs,
    'spinach' => foodSpinach,
    'tomatoes' => foodTomatoes,
    'butter' => foodButter,
    'bread' => foodBread,
    'lemon' => foodLemon,
    'chicken thighs' => foodChickenThighs,
    'carrots' => foodCarrots,
    'greek yogurt' => foodGreekYogurt,
    'bananas' => foodBananas,
    'apples' => foodApples,
    'salmon' => foodSalmon,
    _ => name,
  };

  String recipeTag(String tag) => switch (tag) {
    'One bowl' => oneBowl,
    'Comfort' => comfortFood,
    'Family' => familyDish,
    'Under 15 min' => underFifteen,
    'Breakfast' => breakfastDish,
    'Hands off' => handsOff,
    'Pantry' => pantryDish,
    'No cook' => noCook,
    'High protein' => highProtein,
    'Vegetarian' => vegetarian,
    'Pescatarian' => pescatarian,
    _ => tag,
  };
}
