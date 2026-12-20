import '../../core/models/recipe.dart';
import '../../core/models/user_preferences.dart';
import '../../core/services/recipes/ingredients.dart';
import 'qualitative_reply.dart';
import 'specialist_preview.dart';

/// Remember the requested ingredients, never a snapshot of the fridge.
class MealRequest {
  const MealRequest._(this.foods, this.dinner, this.shown);
  final List<String> foods;
  final bool dinner;
  final Set<String> shown;

  static final _suggest = RegExp(
    r'^(?:what (?:can|should|could) (?:i|we) (?:cook|make)|'
    r'what can i do|(?:give me |suggest )?(?:a |some )?(?:dinner|meal|recipe) ideas?|'
    r'(?:give me |suggest )?a (?:recipe|dinner|meal)|recipe)'
    r'(?: (?:for dinner|tonight))?(?: (?:with|using|for) (.+))?$',
  );
  static final _next = RegExp(
    r'^(?:another(?: one| idea| recipe)?|something else|what else|any other ideas|next)(?: please)?$',
  );

  static MealRequest? parse(String question, MealRequest? last) {
    if (question.length > 160) return null;
    final text = question
        .trim()
        .toLowerCase()
        .replaceAll('’', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceFirst(RegExp(r'[?.!]+$'), '')
        .replaceFirst(RegExp(r',? please$'), '')
        .replaceFirst(
          RegExp(
            r'^(?:(?:could|can|would) you (?:please )?|(?:could|can) i get )',
          ),
          '',
        )
        .replaceFirstMapped(
          RegExp(
            r"^(?:i|we)(?: have|'ve got) (.+?),? (?:any (?:meal|recipe) ideas|what can (?:we|i) (?:make|cook))$",
          ),
          (m) => 'recipe with ${m[1]}',
        );
    if (_next.hasMatch(text)) return last;
    if (const {
      "what's for dinner",
      'what can we have for dinner',
      'what can i cook with what i have',
      'what can i make from my fridge',
    }.contains(text)) {
      return const MealRequest._([], true, {});
    }
    final match = _suggest.firstMatch(text);
    if (match == null || text == 'what can i do') return null;
    final subject = match[1];
    final foods = subject == null
        ? <String>[]
        : subject.split(RegExp(r',\s*(?:and )?| and '));
    if (foods.length > 4 ||
        foods.any((s) => !RegExp(r'^[a-z]+(?: [a-z]+){0,3}$').hasMatch(s))) {
      return null;
    }
    return MealRequest._(
      foods,
      text.contains('dinner') || text.contains('tonight'),
      {},
    );
  }

  ({String text, MealRequest? next}) answer(
    List<Recipe> meals,
    UserPreferences prefs,
  ) {
    for (final meal in meals) {
      if (shown.contains(meal.id) ||
          (dinner && meal.tags.contains('Breakfast'))) {
        continue;
      }
      if (foods.isEmpty && meal.availableIngredients.isEmpty) continue;
      final ingredients = meal.ingredients
          .map((item) => shoppingKey(item.name))
          .toSet();
      if (!foods.every((food) => ingredients.contains(shoppingKey(food)))) {
        continue;
      }
      final dish = englishDish(meal.id, prefs);
      if (dish == null) continue;
      final parts = dish.split('\n\n');
      final available = meal.availableIngredients.map(
        (e) => e.name.toLowerCase(),
      );
      final missing = meal.missingIngredients.map((e) => e.name.toLowerCase());
      final answer = [
        parts.first,
        if (available.isNotEmpty) 'In your kitchen · ${available.join(', ')}',
        if (missing.isNotEmpty)
          'Check before you start · ${missing.join(', ')}',
        parts.last,
      ].join('\n\n');
      if (hasUnverifiedQuantity(answer)) continue;
      return (
        text: answer,
        next: MealRequest._(foods, dinner, {...shown, meal.id}),
      );
    }
    return (
      text: shown.isNotEmpty
          ? 'I’m out of matching ideas. Try a different ingredient.'
          : foods.isEmpty
          ? 'I couldn’t match your kitchen and preferences to a meal. Add groceries in Kitchen or name an ingredient to try.'
          : 'I couldn’t match all those ingredients with your preferences. Try a different combination.',
      next: null,
    );
  }
}
