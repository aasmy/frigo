import '../../core/services/ai/chat_recipes.dart';
import 'english_request.dart';
import 'meal_answer.dart';
import 'recipe_products.dart';

// Only explain a component of the named method. This is not an instruction
// to omit it, an assertion about packaged food, or an invitation to swap it.
const _missing =
    r"(?:(?:i|we) (?:don't have|do not have|have no|ran out of|have run out of|cannot use|can't use)|"
    r"(?:i've|we've) (?:got no|run out of)|(?:i'm|we're|i am|we are) (?:missing|out of))";
const _food = r'(?:the |any |some )?([a-z]+(?:[ -][a-z]+){0,3}?)';
const _dish = r"([a-z& -]+?)";
const _request =
    r"(?:(?:how )?(?:can|could|should|would|may) (?:i|we|you) (?:still )?|"
    r"(?:i|we)(?:(?:'d| would) (?:love|like)| want| need) (?:to )?|"
    r"do you have |how (?:do (?:i|we)|to) )?"
    r"(?:(?:do|cook|prepare|make|get|have|try|show (?:me|us)|help (?:making|preparing|cooking)) )?";
const _exclude =
    r"(?:without|with no|but (?:avoid|skip)|that (?:doesn't|does not) use|"
    r"(?:if|when) (?:i|we) (?:skip|leave out))";

final _dishFirst = RegExp(
  '^$_request$_dish '
  '(?:$_exclude|(?:if|when|but) $_missing) $_food'
  r'(?: at home| tonight| today| for (?:lunch|dinner|breakfast))?$',
);
final _work = RegExp(
  '^(?:will|would|can|could|does) $_dish work '
  '(?:$_exclude|(?:if|when) $_missing) $_food'
  r'$',
);
final _skip = RegExp(
  '^$_request(?:skip|omit|avoid|leave out|leave|remove) $_food '
  '(?:out of|from|in|for|when (?:making|preparing)) $_dish'
  r'(?: tonight| today)?$',
);
final _before = RegExp(
  '^(?:what if )?$_missing $_food for $_dish'
  r'(?:[.,] (?:what now|can (?:i|we) (?:make it anyway|skip (?:it|them)|leave (?:it|them) out)))?$',
);
final _twoParts = RegExp(
  '^$_missing $_food[.,] $_request$_dish'
  r'$',
);
final _short = RegExp(
  '^(?:$_request(?:skip|leave out|omit|avoid)|(?:what if )?$_missing|without) $_food'
  r'$',
);

String? omissionAnswer(String question, MealRequest? previous) {
  if (question.length > 180) return null;
  final text = englishRequest(question).replaceFirst(
    RegExp(r' (?:tonight|today|at home|for (?:dinner|lunch|breakfast))$'),
    '',
  );
  final reverse =
      _before.firstMatch(text) ??
      _twoParts.firstMatch(text) ??
      _skip.firstMatch(text);
  final direct = reverse == null
      ? _work.firstMatch(text) ?? _dishFirst.firstMatch(text)
      : null;
  final product =
      direct?[2] ??
      reverse?[1] ??
      (previous == null ? null : _short.firstMatch(text)?[1]);
  if (product == null) return null;
  final id = MealRequest.resolveTitle(
    direct?[1] ?? reverse?[2] ?? 'it',
    previous,
  );
  final dish = conversationRecipes.where((item) => item.id == id).firstOrNull;
  if (dish == null) return null;
  final listed = dish.allIngredients.where(
    (name) => recipeIncludes(name, product),
  );
  if (listed.isEmpty) return null;
  final pronoun = listed.length != 1 || listed.first.endsWith('s')
      ? 'them'
      : 'it';
  return 'My recipe for ${dish.title} calls for ${listed.join(', ')}. '
      'I don’t have a version without $pronoun. Try a recipe written for the ingredients you have.';
}
