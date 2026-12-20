import '../../core/services/ai/recipe_templates.dart';

// Match a whole description to one reviewed dish. This vocabulary is deliberately
// short. An unknown word may be a different ingredient, restriction or action.
const _signatures = <String, List<Set<String>>>{
  'local-chicken-avocado-rice-bowl': [
    {'chicken', 'avocado', 'rice'},
  ],
  'local-creamy-chicken-pasta': [
    {'chicken', 'pasta', 'creamy'},
    {'chicken', 'pasta', 'cheese'},
  ],
  'local-vegetable-omelette': [
    {'omelette'},
    {'egg', 'spinach', 'cheese'},
  ],
  'local-avocado-egg-toast': [
    {'avocado', 'egg', 'toast'},
    {'avocado', 'egg', 'bread'},
  ],
  'local-one-pan-chicken-vegetables': [
    {'chicken', 'vegetables'},
    {'chicken', 'carrot', 'onion'},
  ],
  'local-tomato-spinach-pasta': [
    {'tomato', 'spinach', 'pasta'},
  ],
  'local-greek-yogurt-breakfast-bowl': [
    {'greek', 'yogurt'},
    {'banana', 'yogurt'},
  ],
  'local-salmon-rice-bowl': [
    {'salmon', 'rice'},
  ],
};

const _forms = {
  'eggs': 'egg',
  'tomatoes': 'tomato',
  'carrots': 'carrot',
  'onions': 'onion',
  'apples': 'apple',
  'bananas': 'banana',
  'avocados': 'avocado',
  'breasts': 'breast',
  'thighs': 'thigh',
  'omelet': 'omelette',
  'yoghurt': 'yogurt',
  'veggies': 'vegetables',
  'veggie': 'vegetables',
  'vegetable': 'vegetables',
  'cheesy': 'cheese',
  'garlicky': 'garlic',
  'toasted': 'toast',
};

final _separator = RegExp(r'[ ,&-]+');
final _allowed = {
  for (final recipe in kRecipeTemplates)
    recipe.id: {
      for (final text in [recipe.title.toLowerCase(), ...recipe.allIngredients])
        for (final token in text.split(_separator)) _forms[token] ?? token,
      if (recipe.id == 'local-vegetable-omelette') ...{'folded', 'wilted'},
      if (recipe.id == 'local-avocado-egg-toast') 'fried',
      if (recipe.id == 'local-one-pan-chicken-vegetables') ...{
        'sheet',
        'roast',
        'roasted',
        'tray',
        'single',
      },
      if (recipe.id == 'local-greek-yogurt-breakfast-bowl') 'plain',
      if (recipe.title.endsWith('Pasta')) 'sauce',
    },
};
final _opening = RegExp(
  r"^(?:i(?:'d| would) (?:really )?(?:like|love)|i (?:want|need|fancy|feel like)|"
  r"i'm craving|let's (?:make|cook)|(?:can|could) (?:i|we) (?:get|have|try|do)|"
  r"what can (?:i|we) (?:make|cook|put together)|how (?:do|can) (?:i|we) (?:prepare|make|cook)|"
  r"is there a way (?:i|we) (?:can|could) (?:make|prepare|cook)|"
  r"share (?:an idea|a recipe) for|help me put together|walk me through|"
  r"show (?:me|us)(?: how to(?: prepare| cook| make)?)?|give (?:me|us)|bring (?:up|back)|"
  r"find(?: me| us)?|suggest|recommend|"
  r"any chance of|(?:how|what) about|do you have) ",
);
final _frame = RegExp(
  r'\b(?:recipe|idea|dish|breakfast|brunch|lunch|dinner|supper|meal|steps)\b',
);
final _links = RegExp(
  r'\b(?:a|an|the|that|some|any|simple|bowl|plate|with|on|and|of|in|for|using|'
  r'from|over|tonight|today|again|please|topped|served|tossed|sliced|diced|'
  r'warm|fresh|melted|mixed|slices|together)\b',
);

String? describedDish(String input) {
  if (input.length > 160) return null;
  if (RegExp(r'\bone\b(?![ -](?:pan|more time)\b)').hasMatch(input)) {
    return null;
  }
  final request = input.replaceFirst(RegExp(r'^(?:tonight|today),? '), '');
  final text = request.replaceFirst(_opening, '');
  if (text == request && !_frame.hasMatch(request)) return null;
  final subject = text
      .replaceFirst(RegExp(r' (?:i|we) could (?:make|cook) at home$'), '')
      .replaceFirst(RegExp(r' (?:once more|one more time)$'), '')
      .replaceAll(RegExp(r'\b(?:a squeeze of|a bed of|a bit of)\b'), ' ')
      .replaceAll(_frame, ' ')
      .replaceAll(_links, ' ')
      .trim();
  if (!RegExp(r'^[a-z ,&-]+$').hasMatch(subject)) return null;
  final parts = {
    for (final word in subject.split(_separator))
      if (word.isNotEmpty) _forms[word] ?? word,
  };
  String? result;
  for (final entry in _signatures.entries) {
    if (!entry.value.any(parts.containsAll)) continue;
    if (_allowed[entry.key]?.containsAll(parts) != true) continue;
    if (result != null) return null;
    result = entry.key;
  }
  return result;
}
