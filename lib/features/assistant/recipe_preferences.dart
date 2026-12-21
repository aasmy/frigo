import '../../core/models/recipe.dart';
import '../../core/models/user_preferences.dart';
import 'english_request.dart';
import 'meal_answer.dart';
import 'meal_filters.dart';

/// Read-only. A recipe matching an ingredient filter does not establish
/// product certification or safety for an allergy.
abstract final class RecipePreferences {
  static const _dish =
      r'(?:it|(?:this|that|the) (?:one|recipe|dish|meal)|this|that)';
  static const _diet = r'(vegan|vegetarian|pescatarian|halal)';
  static final _match = RegExp(
    '^(?:(?:does|would|will) $_dish (?:still )?(?:match|fit|suit|meet|follow|agree with|work with|work for)|is $_dish '
    '(?:still )?(?:compatible|consistent|in line) with|(?:whether|if) $_dish (?:fits|matches|meets)) '
    r'(?:(?:my|our) (?:saved |current |selected )?(?:(?:food |dietary |diet )?preferences|diet|(?:diet )?settings|filters)'
    r'(?: in (?:my |our )?profile)?|the preferences (?:i|we) saved|the (?:diet|preferences) in (?:my|our) profile)$',
  );
  static final _kind = RegExp(
    '^(?:is $_dish (?:a |a good fit for a |suitable for a )?|'
    'does $_dish (?:fit|match|meet) (?:a |the )?|'
    'would $_dish (?:fit|match) (?:a |the )?)$_diet'
    r'(?: dish| meal| recipe| diet| filter)?$',
  );
  static final _saved = RegExp(
    r"^(?:(?:what|which) (?:diet|dietary preference|diet preference|diet filter) "
    r"(?:(?:do|have) (?:i|we) (?:currently )?(?:have )?(?:saved|set|selected)|"
    r"is (?:currently )?(?:saved|selected|set)(?: in (?:my |our )?profile)?)|"
    r"what(?:'s| is) (?:my|our) (?:saved |current |selected )?(?:diet|dietary preference|diet preference|diet filter))$",
  );

  static final _change = RegExp(
    '^(?:(?:can|could|would) you )?(?:set|switch|change|update) (?:my|our|the) '
    '(?:diet|diet filter|dietary preference|food preference) to $_diet'
    r'(?: please)?$',
  );

  static String? answer(
    String input,
    MealRequest? meal,
    UserPreferences prefs,
    List<Recipe> Function() meals,
  ) {
    if (input.length > 140) return null;
    final text = englishRequest(input).replaceFirst(
      RegExp(r'^(?:can you |could you )?(?:tell me|see|check) '),
      '',
    );
    if (_saved.hasMatch(text)) return 'Diet in Profile · ${prefs.diet.label}';
    if (_change.hasMatch(text)) {
      return 'I can’t change your diet in chat. Open Profile to update your food preferences. Nothing changed.';
    }
    final kind = _kind.firstMatch(text)?[1];
    if (kind == null && !_match.hasMatch(text)) return null;
    if (meal == null) {
      return 'Which recipe do you mean? Ask for a dish by name first so I can check its ingredients.';
    }
    final recipe = meal.current(meals(), prefs);
    if (recipe == null) {
      return 'That recipe no longer matches your preferences. Ask for another idea.';
    }
    if (kind == null) {
      return 'It matches your saved preferences, including your ingredient exclusions and cooking time setting.';
    }
    final filter = MealFilters(diet: DietPreference.values.byName(kind));
    if (!filter.permits(recipe)) {
      return 'This version isn’t $kind according to the recipe filter. Your saved preferences haven’t changed.';
    }
    return 'The listed ingredients match the $kind filter. Check the product labels before cooking.';
  }
}
