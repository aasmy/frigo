import '../../core/services/ai/chat_recipes.dart';
import '../../core/services/ai/recipe_templates.dart';
import 'english_request.dart';
import 'meal_answer.dart';
import 'portion_answer.dart';

/// A recipe gives us ingredient names, never their measurements. A serving
/// or a weight for the whole dish cannot be assigned to one of its parts.
class RecipeNutrition {
  const RecipeNutrition._(this.dish, this.nutrients);

  final RecipeTemplate dish;
  final List<Nutrient> nutrients;
  List<String> get pending => dish.allIngredients;

  String get prompt =>
      'I can’t verify a total or a serving for ${dish.title}. '
      'What’s the edible weight of each ingredient in grams?\n\n'
      'My recipe lists ${pending.join(', ')}.\n\n'
      'Send a raw ingredient and its weight together. I can check supported '
      'foods separately. For packaged ingredients, check the label.';

  static const _field =
      r'(?:calories|calorie count|energy|kcal|protein|carbs|carbohydrates|fat|'
      r'fib(?:er|re)|potassium|sodium|macros|nutrition(?:al)?(?: facts| information| breakdown)?)';
  static const _fields = '($_field(?: (?:and|&) $_field)*)';
  static final _lead = RegExp(
    r'^(?:(?:can|could|would|will) you (?:please )?)?'
    r'(?:(?:show|give|tell) (?:me|us)|calculate|work out|check|'
    r'(?:can|could|may) (?:i|we) (?:see|have|get)) ',
  );
  static final _ask = RegExp(
    r"^(?:(?:what(?:'s| is| are)|how many|how much) )?(?:the )?"
    '$_fields'
    r'(?: content)?(?: (?:is|are|would be)(?: there)?)?'
    r'(?: per (?:serving|portion))?(?: (?:in|of|for) (.+))?$',
  );
  static final _contains = RegExp(
    '^how (?:much|many) $_fields (?:does|do) (.+?) (?:have|contain)'
    r'$',
  );
  static final _serving = RegExp(
    r'^(?:(?:a|one|my|the) (?:serving|portion|plate|bowl) of |'
    r'[0-9]+(?:\.[0-9]+)? ?(?:grams?|g|kg|ounces?|oz)(?: of)? )',
  );
  static final _bare = RegExp(
    r"^(?:(?:it|they|this|that|(?:the|my) (?:whole )?(?:dish|meal|batch|portion|bowl|serving)) "
    r"(?:weighs?|is|are|weighed|was|were) )?(?:about )?"
    r"[0-9]+(?:\.[0-9]+)?(?: ?(?:grams?|g|kg|ounces?|oz))?(?: in total| total| altogether)?$",
  );

  static RecipeNutrition? parse(
    String input,
    MealRequest? previous,
    RecipeNutrition? current,
  ) {
    if (input.length > 180) return null;
    final text = englishRequest(input);
    if (current != null && _bare.hasMatch(text)) return current;
    final body = text
        .replaceFirst(RegExp(r'^and '), '')
        .replaceFirst(_lead, '')
        .replaceFirst(
          RegExp(
            r' (?:per (?:serving|portion)|for (?:dinner|lunch|breakfast))$',
          ),
          '',
        );
    final match = _contains.firstMatch(body) ?? _ask.firstMatch(body);
    if (match == null) return null;
    final name = (match[2] ?? 'it')
        .replaceFirst(_serving, '')
        .replaceFirst(RegExp(r'^(?:a |my |the )?homemade '), '');
    final last = current?.dish.id ?? previous?.shown.lastOrNull;
    final String? id;
    if (const {
      'it',
      'this',
      'that',
      'this recipe',
      'that recipe',
      'this dish',
      'that dish',
      'this meal',
      'that meal',
    }.contains(name)) {
      id = last;
    } else {
      final plain = name.replaceFirst(RegExp(r'^(?:this|that) '), '');
      final exact = MealRequest.resolveTitle(plain, null);
      if (exact != null || name == plain) {
        id = exact;
      } else {
        if (!const {
          'salad',
          'soup',
          'smoothie',
          'sandwich',
          'bowl',
          'omelette',
          'curry',
          'pancakes',
          'tacos',
          'quesadilla',
          'risotto',
        }.contains(plain)) {
          return null;
        }
        final prior = conversationRecipes
            .where((item) => item.id == last)
            .firstOrNull;
        if (prior == null || !prior.title.toLowerCase().endsWith(' $plain')) {
          return null;
        }
        id = last;
      }
    }
    if (id == null) return null;
    final dish = conversationRecipes.where((d) => d.id == id).firstOrNull;
    if (dish == null) return null;
    final nutrients = <Nutrient>{};
    for (final name in match[1]!.split(RegExp(r' (?:and|&) '))) {
      nutrients.addAll(switch (name) {
        'calories' ||
        'calorie count' ||
        'energy' ||
        'kcal' => [Nutrient.energy],
        'carbohydrates' => [Nutrient.carbs],
        'fibre' => [Nutrient.fiber],
        'macros' => [Nutrient.protein, Nutrient.carbs, Nutrient.fat],
        _ when name.startsWith('nutrition') => Nutrient.values,
        _ => [Nutrient.values.byName(name)],
      });
    }
    return RecipeNutrition._(dish, List.unmodifiable(nutrients));
  }
}
