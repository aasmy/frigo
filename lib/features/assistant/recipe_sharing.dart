import '../../core/services/recipes/ingredients.dart';
import 'meal_filters.dart';

final _sharing = RegExp(
  r'^(?:(?:(?:can|could|would|will) you (?:please )?)?share|'
  r'(?:(?:do|would) you )?mind sharing) (.+)$',
);
final _recipe = RegExp(
  r'\b(?:recipe|ingredients|instructions|steps|directions|method)\b',
);
final _destination = RegExp(
  r'\b(?:to(?! make\b)|via|by|on|through|over|into|online|publicly|externally|'
  r'e-?mail|phone|send|text|message|link|post|upload|forward|chat|account)\b|[@:/]',
);

// “Share a recipe” can mean “show it here”. Never remove a recipient or
// delivery channel to force a match. Ambiguous targets stay unsupported.
String? localRecipeShare(String text) {
  if (text.length > 160) return null;
  final match = _sharing.firstMatch(text);
  if (match == null) return null;
  final request = match[1]!.replaceFirst(RegExp(r' with (?:me|us)$'), '');
  if (!_recipe.hasMatch(request) || _destination.hasMatch(request)) return null;
  final withFood = RegExp(r'\bwith (.+)$').firstMatch(request);
  if (withFood != null) {
    final foods = withFood[1]!.split(RegExp(r',\s*(?:and )?| (?:and|&) '));
    for (final food in foods) {
      if (!MealFilters.recognizes(food) && catalogShoppingName(food) == null) {
        return null;
      }
    }
  }
  return 'show me $request';
}
