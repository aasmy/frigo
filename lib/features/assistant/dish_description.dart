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
    {'chicken', 'pasta', 'milk', 'sauce'},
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
      if (recipe.id == 'local-greek-yogurt-breakfast-bowl') ...{
        'plain',
        'fruit',
      },
      if (recipe.title.endsWith('Pasta')) 'sauce',
    },
};
final _lead = RegExp(
  r'^(?:tonight|today|for (?:dinner|lunch|breakfast|brunch|supper)),? ',
);
final _opening = RegExp(
  r"^(?:(?:i|we)(?:'d| would) (?:really )?(?:like|love)|(?:i|we) (?:want|need|fancy|feel like|could go for)|"
  r"(?:i'm|we're|i am|we are) (?:craving|in the mood for|thinking of|looking for|after)|"
  r"let's (?:make|cook|try)|(?:can|could|may) (?:i|we) (?:get|have|try|see|do)|"
  r"what can (?:i|we) (?:make|cook|put together)(?: from)?|how (?:do|can) (?:i|we) (?:prepare|make|cook|put together)|"
  r"how (?:do|can) (?:i|we)(?= roast )|"
  r"is there a way (?:(?:i|we) (?:can|could)|to) (?:make|prepare|cook)|"
  r"(?:share|help (?:me|us)|walk (?:me|us) through|teach (?:me|us) how to)|"
  r"mind (?:showing (?:me|us)|sharing|finding)|looking (?:for|to)|"
  r"(?:show|tell) (?:me|us)(?: how (?:to|you))?|give (?:me|us)|bring (?:up|back)|"
  r"find(?: me| us)?|suggest|recommend|pull up|"
  r"any chance of(?: finding| getting)?|(?:how|what) about|do you have) ",
);
final _frame = RegExp(
  r'\b(?:(?:full )?recipe|ideas?|dish|breakfast|brunch|lunch|dinner|supper|meal|steps|method|instructions|directions|would be (?:great|nice)$)\b',
);
// These are complete phrases. Unknown words outside the framing still have
// to belong to one dish, including the cut of meat and cooking method.
final _preparation = RegExp(
  r'^(?:(?:how )?to )?(?:make|prepare|cook|serve|try|making|cooking|put together) ',
);
final _closing = RegExp(
  r' (?:at home|for me|for us|this morning|this evening|once more|one more time)$',
);
final _links = RegExp(
  r'\b(?:a|an|the|that|some|any|simple|bowl|plate|with|on|and|of|in|for|using|'
  r'over|into|alongside|through|tonight|today|again|please|topped|served|tossed|sliced|diced|'
  r'warm|fresh|melted|mixed|slices|together)\b',
);

String? describedDish(String input) {
  if (input.length > 160) return null;
  if (RegExp(r'\bone\b(?![ -](?:pan|more time)\b)').hasMatch(input)) {
    return null;
  }
  final request = input
      .replaceFirst(_lead, '')
      .replaceFirstMapped(
        RegExp(
          r'^(?:i|we) have ([a-z ,&-]+)[.] what can (?:i|we) (?:make|cook|put together)$',
        ),
        (match) => 'what can we make from ${match[1]}',
      )
      .replaceFirst(
        RegExp(r' sounds good(?= for (?:brunch|lunch|dinner|breakfast)$)'),
        '',
      );
  final text = request.replaceFirst(_opening, '');
  if (text == request && !_frame.hasMatch(request)) return null;
  final subject = text
      .replaceFirst(_preparation, '')
      .replaceFirst(RegExp(r' (?:i|we) could (?:make|cook) at home$'), '')
      .replaceFirst(_closing, '')
      .replaceAll(
        RegExp(
          r'\b(?:a squeeze of|a bed of|a bit of|made with|made using|from scratch)\b',
        ),
        ' ',
      )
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
