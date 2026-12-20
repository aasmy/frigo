import '../../core/models/recipe.dart';
import '../../core/models/user_preferences.dart';
import '../../core/services/ai/chat_recipes.dart';
import '../../core/services/recipes/ingredients.dart';
import '../../core/services/recipes/recipe_diet.dart';

/// Temporary constraints narrow an already preference-filtered list.
/// They never change the saved diet or certify an allergen exclusion.
class MealFilters {
  const MealFilters({
    this.diet = DietPreference.none,
    this.excluded = const [],
    this.breakfast = false,
    this.quick = false,
    this.noCook = false,
  });

  final DietPreference diet;
  final List<String> excluded;
  final bool breakfast;
  final bool quick;
  final bool noCook;

  bool get specific =>
      quick ||
      noCook ||
      breakfast ||
      diet != DietPreference.none ||
      excluded.isNotEmpty;

  // An omelette also works for breakfast. Keep it available for dinner.
  static bool canServeForBreakfast(Recipe recipe) =>
      recipe.tags.contains('Breakfast') ||
      recipe.id == 'local-vegetable-omelette';

  bool permits(Recipe recipe) {
    if (!specific) return true;

    if (noCook && !recipe.tags.contains('No cook')) return false;
    if (breakfast && !canServeForBreakfast(recipe)) return false;
    final template = conversationRecipes
        .where((t) => t.id == recipe.id)
        .firstOrNull;
    return template != null &&
        (!quick || template.fitsTime(15)) &&
        template.diets.contains(diet) &&
        RecipeDiet.allowsRecipe(recipe, diet: diet, exclude: excluded);
  }

  static final _known = {
    for (final t in conversationRecipes)
      for (final name in t.allIngredients) ingredientKey(name),
  };
  static const _groups = {
    'dairy': ['milk', 'butter', 'cheese', 'yogurt', 'cream'],
    'cream': ['cream'],
    'fish': ['salmon', 'tuna'],
    'tuna': ['tuna'],
    'beans': ['beans'],
    'black beans': ['black beans'],
    'sesame': ['sesame'],
    'sesame seed': ['sesame'],
    'sesame seeds': ['sesame'],
    'chickpeas': ['chickpeas'],
    'lentils': ['lentils'],
    'oats': ['oats'],
    'oat': ['oats'],
    'chicken': ['chicken'],
    'soy': ['soy'],
    'meat': [
      'chicken',
      'beef',
      'pork',
      'lamb',
      'turkey',
      'fish',
      'salmon',
      'tuna',
    ],
  };
  static bool recognizes(String name) =>
      _groups.containsKey(name) || _known.contains(ingredientKey(name));
  static final _diet = RegExp(
    r'\b(vegetarian|vegan|pescatarian|halal) (?=(?:[a-z]+ ){0,3}(?:meal|dish|recipes?|dinner|breakfast|omelet(?:te)?|ideas?|bowl|pasta|toast|'
    '$chatDishNouns'
    r')\b)',
  );
  static final _without = RegExp(
    r',? (?:(?:and |but )?(?:without|no|hold)|with no) (.+?)( for (?:dinner|lunch|supper)| tonight)?$',
  );
  static final _noCook = RegExp(
    r" (?:that )?(?:i|we) (?:don't|do not) (?:have|need) to cook,?(?=$| (?:with|using|featuring|without) )|"
    r'\bno[ -]cook (?=(?:[a-z]+ )?(?:breakfast|meal|dish|recipes?|dinner|omelet(?:te)?|ideas?|'
    '$chatDishNouns'
    r')\b)|'
    r" (?:that|which) (?:doesn't|does not) (?:need|require) cooking$|"
    r',? (?:(?:and |but )?no|without) (?:any )?cooking(?: (?:needed|required))?$',
  );
  static final _breakfast = RegExp(
    r' (?:tonight |today |tomorrow )?for (?:my |our )?breakfast(?: today| tomorrow)?$',
  );

  static ({String text, MealFilters filters})? extract(String text) {
    final noCook = _noCook.hasMatch(text);
    text = text.replaceFirst(_noCook, '');
    // Keep the time constraint when asking for another option or a swap.
    final speed = RegExp(
      r'\b(?:quick|fast) (?!(?:overview|rundown|summary|walkthrough)\b)'
      r'(?=(?:[a-z-]+ ){0,5}(?:meal|dish|recipes?|dinner|breakfast|omelet(?:te)?|ideas?|bowl|pasta|toast|'
      '$chatDishNouns'
      r'|vegetables|to make|i can|we can)\b)',
    );
    final quick = speed.hasMatch(text);
    text = text
        .replaceFirst(speed, '')
        .replaceFirst(RegExp(r'\b(?:meatless|veggie)\b'), 'vegetarian');
    final breakfast =
        _breakfast.hasMatch(text) || RegExp(r'\bbreakfast\b').hasMatch(text);
    text = text.replaceFirst(_breakfast, '');
    final excluded = <String>[];
    final omit = _without.firstMatch(text);
    if (omit != null) {
      for (final raw in omit[1]!.split(
        RegExp(r',\s*(?:(?:and|or) )?| (?:and|or|&) '),
      )) {
        final name = raw.replaceFirst(RegExp(r'^(?:any|the) '), '');
        final group = _groups[name];
        final key = ingredientKey(name);
        // Never discard an unrecognized part of a restriction.
        if (!recognizes(name)) return null;
        excluded.addAll(group ?? [key]);
      }
      text = text.substring(0, omit.start) + (omit[2] ?? '');
    }
    final diet = _diet.firstMatch(text);
    if (diet != null) text = text.replaceFirst(_diet, '');
    return (
      text: text,
      filters: MealFilters(
        diet: diet == null
            ? DietPreference.none
            : DietPreference.values.byName(diet[1]!),
        excluded: excluded,
        breakfast: breakfast,
        quick: quick,
        noCook: noCook,
      ),
    );
  }
}
