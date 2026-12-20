import '../../core/services/ai/recipe_templates.dart';
import '../../core/services/recipes/ingredients.dart';

/// A change of ingredient can require a different cooking method. Only
/// suggest a complete, related recipe that already uses the new ingredient.
class RecipeSwap {
  const RecipeSwap._(this.remove, this.add);
  final String remove;
  final String add;

  static final _replace = RegExp(
    r'^(?:replace|swap) (?:the )?([a-z]+(?: [a-z]+){0,2}) (?:with|for) (?:some |the )?([a-z]+(?: [a-z]+){0,2})$',
  );
  static final _instead = RegExp(
    r'^use (?:some |the )?([a-z]+(?: [a-z]+){0,2}) instead of (?:the )?([a-z]+(?: [a-z]+){0,2})$',
  );

  static RecipeSwap? parse(String question) {
    if (question.length > 160) return null;
    final text = question
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceFirst(
          RegExp(r'^(?:(?:can|could|may|should) (?:i|we|you) |please )'),
          '',
        )
        .replaceFirst(RegExp(r'(?:,? please)?[?.!]*$'), '');
    final forward = _replace.firstMatch(text);
    final reverse = _instead.firstMatch(text);
    if (forward == null && reverse == null) return null;
    return RecipeSwap._(
      shoppingKey(forward?[1] ?? reverse![2]!),
      shoppingKey(forward?[2] ?? reverse![1]!),
    );
  }

  bool related(RecipeTemplate original, RecipeTemplate other) {
    final before = recipeStock(original.coreIngredients);
    final after = recipeStock(other.coreIngredients);
    if (!before.contains(remove) ||
        before.contains(add) ||
        !after.contains(add) ||
        recipeStock(other.allIngredients).contains(remove)) {
      return false;
    }
    // Shared salt, oil or pepper alone do not make a useful alternative.
    return original.coreIngredients.any(
      (food) =>
          !suppliedIngredients(food).contains(remove) &&
          after.contains(recipeFoodKey(food)),
    );
  }
}
