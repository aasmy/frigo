import '../../core/models/recipe.dart';
import '../../core/models/user_preferences.dart';
import '../../core/services/ai/recipe_templates.dart';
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
  });

  final DietPreference diet;
  final List<String> excluded;
  final bool breakfast;
  final bool quick;

  bool get specific =>
      quick || breakfast || diet != DietPreference.none || excluded.isNotEmpty;

  bool permits(Recipe recipe) {
    if (!specific) return true;
    if (quick && recipe.cookingMinutes > 15) return false;
    if (breakfast && !recipe.tags.contains('Breakfast')) return false;
    final template = kRecipeTemplates
        .where((t) => t.id == recipe.id)
        .firstOrNull;
    return template != null &&
        template.diets.contains(diet) &&
        RecipeDiet.allowsRecipe(recipe, diet: diet, exclude: excluded);
  }

  static final _known = {
    for (final t in kRecipeTemplates)
      for (final name in t.allIngredients) ingredientKey(name),
  };
  static const _groups = {
    'dairy': ['milk', 'butter', 'cheese', 'yogurt'],
    'fish': ['salmon'],
    'chicken': ['chicken'],
    'meat': ['chicken', 'beef', 'pork', 'lamb', 'turkey', 'fish', 'salmon'],
  };
  static bool recognizes(String name) =>
      _groups.containsKey(name) || _known.contains(ingredientKey(name));
  static final _diet = RegExp(
    r'\b(vegetarian|vegan|pescatarian|halal) (?=(?:[a-z]+ )?(?:meal|dish|recipe|dinner|breakfast|ideas?)\b)',
  );
  static final _without = RegExp(
    r',? (?:(?:and |but )?(?:without|no)|with no) (.+)$',
  );
  static final _breakfast = RegExp(
    r' (?:tonight |today |tomorrow )?for breakfast$',
  );

  static ({String text, MealFilters filters})? extract(String text) {
    // Keep the time constraint when asking for another option or a swap.
    final speed = RegExp(
      r'\b(?:quick|fast) (?=(?:[a-z]+ )?(?:meal|dish|recipe|dinner|breakfast|ideas?|to make|i can|we can)\b)',
    );
    final quick = speed.hasMatch(text);
    text = text
        .replaceFirst(speed, '')
        .replaceFirst(RegExp(r'\bmeatless\b'), 'vegetarian');
    final breakfast =
        _breakfast.hasMatch(text) ||
        RegExp(r'\bbreakfast(?: ideas?| with| using|$)').hasMatch(text);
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
      text = text.substring(0, omit.start);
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
      ),
    );
  }
}
