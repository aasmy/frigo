import '../../core/services/ai/chat_recipes.dart';
import 'method_style.dart';

// Match a whole description to one reviewed dish. This vocabulary is deliberately
// short. An unknown word may be a different ingredient, restriction or action.
const _alternatives = <String, List<Set<String>>>{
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
    {'chicken', 'thigh', 'carrot', 'sheet', 'pan'},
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
  'chat-red-lentil-soup': [
    {'lentil', 'soup'},
    {'lentil', 'cumin'},
  ],
  'chat-chickpea-salad': [
    {'chickpea', 'cucumber'},
    {'chickpea', 'parsley'},
  ],
  'chat-cucumber-salad': [
    {'cucumber', 'dill'},
  ],
  'chat-hummus': [
    {'chickpea', 'tahini'},
    {'chickpea', 'dip'},
  ],
  'chat-black-bean-tacos': [
    {'black', 'bean', 'tortilla'},
  ],
  'chat-cheese-quesadilla': [
    {'cheese', 'tortilla'},
  ],
  'chat-tuna-sandwich': [
    {'canned', 'tuna', 'bread'},
  ],
  'chat-garlic-spaghetti': [
    {'spaghetti', 'garlic'},
    {'pasta', 'garlic', 'olive', 'oil'},
  ],
  'chat-mushroom-risotto': [
    {'mushroom', 'arborio'},
  ],
  'chat-spinach-banana-smoothie': [
    {'spinach', 'banana', 'blend'},
  ],
  'chat-guacamole': [
    {'avocado', 'dip'},
    {'avocado', 'cilantro'},
  ],
};

const _forms = {
  'tacos': 'taco',
  'mushrooms': 'mushroom',
  'pancakes': 'pancake',
  'smoothies': 'smoothie',
  'oat': 'oats',
  'beans': 'bean',
  'tortillas': 'tortilla',
  'sandwiches': 'sandwich',
  'quesadillas': 'quesadilla',
  'eggs': 'egg',
  'tomatoes': 'tomato',
  'carrots': 'carrot',
  'onions': 'onion',
  'apples': 'apple',
  'bananas': 'banana',
  'avocados': 'avocado',
  'breasts': 'breast',
  'thighs': 'thigh',
  'lentils': 'lentil',
  'chickpeas': 'chickpea',
  'cucumbers': 'cucumber',
  'tinned': 'canned',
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
Set<String> _words(String text) => {
  for (final word in text.toLowerCase().split(_separator))
    if (word.isNotEmpty) _forms[word] ?? word,
};

// A new chat method recognizes its complete name in any word order.
// Shorter descriptions need a distinct combination of ingredients.
final _signatures = {
  for (final recipe in conversationRecipes)
    recipe.id: [_words(recipe.title), ...?_alternatives[recipe.id]],
};
final _allowed = {
  for (final recipe in conversationRecipes)
    recipe.id: {
      ..._words(recipe.title),
      for (final ingredient in recipe.allIngredients) ..._words(ingredient),
      if (recipe.id == 'chat-hummus' || recipe.id == 'chat-guacamole') 'dip',
      if (recipe.title.endsWith('Salad')) ...{'dressing', 'tossing'},
      if (recipe.id == 'chat-cheese-quesadilla') ...{
        'folded',
        'crispy',
        'crisp',
      },
      if (recipe.id == 'chat-garlic-spaghetti') ...{'pasta', 'sauce'},
      if (recipe.id == 'chat-mushroom-risotto') ...{'creamy', 'browned'},
      if (recipe.id == 'chat-spinach-banana-smoothie') ...{
        'green',
        'creamy',
        'blend',
      },
      if (recipe.id == 'chat-overnight-oats') ...{'chilled', 'cold'},
      if (recipe.id == 'chat-egg-fried-rice') 'scrambled',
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

// Only an explanation of preparation is a method. A breakdown of cost,
// nutrition, or groceries still belongs to its original task.
final _breakdown = RegExp(
  r"^(?:(?:can|could|would) (?:somebody|someone) (?:please )?)?"
  r"(?:(?:explain|break down|describe|show (?:me|us)) (?:the )?(?:process of |steps (?:for|to) )?|"
  r"(?:(?:give|show) (?:me|us) |(?:i|we)(?: want| need| would like|'d like) )?"
  r"(?:a |the )?(?:simple |quick |brief )?breakdown of (?:the steps (?:for|to) )?)"
  r"(?:how (?:to|you|(?:i|we) (?:can|should)) )?"
  r"(?=(?:mak(?:e|ing)|cook(?:ing)?|prepar(?:e|ing)|put(?:ting)? together) )",
);

// Match the speaker and the requested operation together. An offer to
// demonstrate a recipe or a question about its cost is a different request.
final _lesson = RegExp(
  r"^(?:(?:can|could|would) (?:someone|somebody) (?:please )?|kindly )?"
  r"(?:"
  r"(?:(?:i'm|i am|we're|we are) (?:still )?(?:new to cooking|a (?:novice|beginner|new cook)) and |(?:i|we) )"
  r"(?:want|need) to (?:understand|learn) |"
  r"(?:i'm|i am|we're|we are) (?:trying to learn|curious about) |"
  r"(?:i|we)(?:'d| would) (?:like|love) it if you (?:could|would) |"
  r"(?:i|we)(?:'d like| would like| want| need) you to |"
  r"(?:can|could|may) (?:i|we) see |"
  r"(?=(?:describe|explain|show|tell|teach|take) ))"
  r"(?:(?:show|tell|teach) (?:me|us|a novice|a beginner|a new cook) |"
  r"take (?:me|us) through |describe |explain )?"
  r"(?:how (?:you(?: would)?|to) |the way you |"
  r"(?:the |your )(?:method|process|steps|way) (?:you use )?(?:of|to|for) )"
  r"(?=(?:mak(?:e|ing)|cook(?:ing)?|prepar(?:e|ing)|put(?:ting)? together) )",
);

String? lessonRequest(String text) {
  final source = MethodStyle.removePlainWords(text).replaceFirst(
    RegExp(r'^(?:(?:can|could|would|will) you (?:please )?|please )'),
    '',
  );
  if (!_lesson.hasMatch(source)) return null;
  return source
      .replaceFirst(_lesson, 'show me ')
      .replaceFirst(RegExp(r' for (?:my|our|your) family$'), '')
      .replaceFirst(
        RegExp(r' for your (?=breakfast$|lunch$|dinner$|supper$)'),
        ' for ',
      );
}

String methodWording(String text) {
  final plain = MethodStyle.plainWords.hasMatch(text);
  final request = plain
      ? MethodStyle.removePlainWords(text).replaceFirst(
          RegExp(r'^put (?:the )?(?:steps|instructions|method) for '),
          'show me how to make ',
        )
      : text;
  return request
      .replaceFirstMapped(
        RegExp(
          r"^(?:i'm|i am|we're|we are) thinking of (?:making|cooking|preparing) (.+?)[.,] (?:can|could|would) you show (?:me|us) how$",
        ),
        (m) => 'show me how to make ${m[1]}',
      )
      .replaceFirst(_breakdown, 'show me ')
      .replaceFirst(RegExp(r' for (?:me|us) (?=today$|tonight$)'), ' ');
}

// Only remove a request to explain a preparation. Keep the complete dish,
// including any extra product or restriction, for the normal recipe checks.
const _newCook =
    r'(?:a (?:beginner|novice|new cook|first[- ]time cook)|someone (?:who is )?new(?: to cooking)?)';
const _want = r"(?:i|we)(?:'d like| would like| want| need)";
final _instruction = RegExp(
  '^(?:(?:guide|take|lead|walk|talk) $_newCook through |'
  '(?:$_want you to )?explain how (?:to|you|(?:i|we) (?:should|could|can)) |'
  '$_want (?:clear |simple )?(?:directions|instructions|steps) (?:on how to|for|to) |'
  r'(?:(?:give|show) (?:me|us) |lay out )(?:(?:a|the|your) )?(?:clear |simple )?'
  r'(?:method|steps|instructions|directions) (?:for|on how to|to) |'
  r'(?:do you know|is there) (?:a |an )?(?:easy|simple|straightforward) way to )'
  r'(?=(?:cook|make|prepare|cooking|making|preparing|put(?: [a-z &-]+)? together)\b)',
);
// A two-sentence request is safe to join only when the second sentence
// is entirely a reference back to the first. Preserve every other clause.
final _ready = RegExp(
  r"^(?:(?:i'm|we're|we are|i am) ready to (?:try )?|(?:i|we) want to try )"
  r"((?:mak(?:e|ing)|prepar(?:e|ing)|cook(?:ing)?) [a-z &,-]+)[.!] "
  r"(?:(?:can|could|would) you show (?:me|us) how|how (?:do|can) (?:i|we) do (?:it|that))$",
);
final _firstAttempt = RegExp(
  r"^(?:(?:i|we) have|(?:i|we)'ve) never (?:made|prepared|cooked) "
  r"([a-z &-]+?)(?: before)?[.,!] (?:how (?:do|can|should) (?:i|we) "
  r"(?:make|cook|prepare) (?:it|them|that|this|these)|"
  r"(?:can|could|would) you show (?:me|us) how)$",
);
final _learner = RegExp(
  '^(?:how (?:would|could|can|should|does) $_newCook (?:go about )?|'
  '(?:guide|take|lead|walk|talk) $_newCook through |'
  '(?:give|show|teach) $_newCook (?:easy |simple )?(?:steps|directions|instructions) for |'
  r"where (?:do|should) (?:i|we) start (?:if|when) (?:i|we) want to |"
  '(?:what|which) steps (?:can|should|could|does|would) (?:i|we|$_newCook) follow to |'
  r"(?:i'm|we're|i am|we are) (?:trying|hoping) to (?:learn|understand) (?:how to |to |(?:your |the )?recipe for )|"
  r"(?:i|we)(?: could (?:really )?use| need|(?: would|'d) (?:like|love)) (?:a little |some |your |a bit of )?help (?:with |to )?|"
  r"(?:teach|show|explain to) (?:us|me) (?:the )?steps (?:involved in|for|to) )"
  r"(?=[a-z])",
);
final _overview = RegExp(
  r"^(?:(?:give|show) (?:me|us) |(?:can|could|may) (?:i|we) (?:get|have) )?"
  r"(?:(?:a|an|the) )?(?:(?:brief|quick|short|simple) )?"
  r"(?:overview|summary|rundown|walkthrough) of (?:how (?:to|you|i|we) |(?=making |preparing |cooking ))",
);
final _opening = RegExp(
  r"^(?:what(?:'s| is) your approach to|(?:what|which) steps (?:do|would|should) (?:i|we|you) take (?:for|to)|"
  r"what should (?:i|we) do to|got a way to|is there a recipe you know for|"
  r"(?:i|we) keep coming back to(?= .+\. how (?:do|would) you put it together$)) |"
  r"^(?:what(?:'s| is) (?:a |the |your )?(?:(?:good|simple|easy|easiest) )?(?:(?:way|method) (?:to|of|for)|recipe for)|"
  r"(?:what steps (?:do|should) (?:i|we) follow|what do (?:i|we) do|teach (?:me|us)|explain how) to|"
  r"how (?:do|can|would|should) (?:i|we|you) go about|"
  r"(?:what|which) (?:method|technique) (?:do|would) you (?:use|suggest|recommend) (?:to|for)|"
  r"(?:let (?:me|us) know|explain)(?= (?:how|the|your) )|do you know (?:how to|a (?:recipe|method) for)|"
  r"(?:got|have you got) (?:a |any )?(?:recipe|ideas?|(?:cooking )?(?:directions|instructions)) for|(?:any )?ideas? for|"
  r"(?:what|which) (?:recipe|dish) (?:combines|uses|features)|what do (?:i|we) do with|"
  r"(?:what|which) (?:(?:lunch|dinner|supper|meal) )?(?:idea|recipe|dish) (?:would|could) you (?:suggest|recommend)|"
  r"(?:do (?:i|we) have|is there)(?= (?:[a-z]+ ){0,5}(?:recipe|dish|meal|idea)\b)|"
  r"(?:how (?:do|can|could|would|should) (?:i|we|you)|(?:can|could|may) (?:i|we)) "
  r"(?:turn|use|prep|prepare|make|cook|put together|throw together|toss|mix|serve|dress)|"
  r"how (?:do|can|would) (?:i|we|you) put(?= .+ together\b)|"
  r"(?:can|could|may) (?:i|we)(?= blend )|"
  r"(?:talk|guide|take|walk) (?:me|us) through|show(?! (?:me|us)\b)|make|cook|prepare) |"
  r"^(?:(?:i|we)(?:'d| would) (?:really )?(?:like|love)|(?:i|we) (?:want|need|fancy|feel like|could (?:really )?go for)|"
  r"(?:i'm|we're|i am|we are) (?:really )?(?:craving|in the mood for|thinking of|looking (?:for|to)|after|hoping to|keen to)|"
  r"let's (?:make|cook|try)|(?:can|could|may) (?:i|we) (?:get|have|try|see|do)|"
  r"what can (?:i|we) (?:make|cook|put together)(?: from)?|"
  r"how (?:do|can) (?:i|we)(?= roast )|(?:teach|show) (?:me|us) to(?= roast )|"
  r"is there (?:a |a simple |a good |an easy )way (?:(?:i|we) (?:can|could)|to) (?:make|prepare|cook)|"
  r"(?:share|help (?:me|us)|teach (?:me|us) how (?:to|you))|"
  r"mind (?:showing (?:me|us)|sharing|finding)|looking (?:for|to)|"
  r"(?:show|tell) (?:me|us)(?: how (?:to|you(?:'d)?))?|give (?:me|us)|bring (?:up|back)|"
  r"find(?: me| us)?|suggest|recommend|pull up|"
  r"any chance of(?: finding| getting)?|(?:how|what) about(?: you)?|do you have) ",
);
final _frame = RegExp(
  r'\b(?:(?:full )?recipe|ideas?|dish|breakfast|brunch|lunch|dinner|supper|meal|steps|method|(?:cooking )?(?:instructions|directions)|would be (?:great|nice)$)\b',
);
// These are complete phrases. Unknown words outside the framing still have
// to belong to one dish, including the cut of meat and cooking method.
// These introductions request a method. Preserve any preparation specified
// after them so that a roast, a dip and a blended dish stay distinct.
final _methodIntro = RegExp(
  r'^(?:(?:to )?(?:learn|know|see|understand) (?:how (?:to|you)|to) |teach (?:me|us) (?:how )?to |(?:some |a few )?(?:tips|pointers) (?:on|for) |'
  r'follow (?:a |the |your )?recipe for |(?:the |your )?(?:process of|approach to|steps to follow for) |'
  r'(?:(?:a|the|your) )?(?:(?:simple|good|easy) )?'
  r'(?:(?:cooking )?(?:method|way|directions|steps|instructions|technique)) (?:for|to|of) |'
  r'(?:something like|to try|try) (?=making |cooking |preparing |.+ (?:salad|soup|bowl)\b))',
);
final _preparation = RegExp(
  r'^(?:how you |(?:how )?to |(?:some )?help (?:with )?)?(?:try |a go at )?'
  r'(?:make|prep|prepare|cook|serve|use|try|making|cooking|preparing|turn(?:ing)?|mix|pair|(?:put|putting|throw) together) ',
);
final _closing = RegExp(
  r' (?:(?:in a (?:simple|straightforward) way|at home|in (?:my|our|your|the) (?:own )?kitchen)(?: tonight| today| this (?:morning|evening)| for (?:lunch|dinner|me|us)| this weekend)?|for me|for us|this morning|this evening|(?:for )?tomorrow morning|right now|once more|one more time)$',
);
final _links = RegExp(
  r'\b(?:a|an|the|that|some|any|simple|classic|homemade|bowl|plate|with|on|and|of|in|for|using|featuring|involving|'
  r'over|into|alongside|through|tonight|today|again|please|topped|served|tossed|sliced|diced|'
  r'warm|fresh|melted|mixed|slices|chopped|together)\b',
);

// Test adjacent product names before dropping connecting words. Sesame
// tahini and olive oil do not imply sesame oil. “Garlic and salt” is not
// a request for garlic salt. Use the actual list for the selected dish.
final _productPair = RegExp(
  r'\b([a-z]+)[ -]+(?=(oil|salt|pepper|sauce|powder|broth|stock|tahini|'
  r'milk|butter|yogh?urt|bread)\b)',
);
// A qualifier on a requested ingredient differs from words in the title
// itself, such as “salmon rice bowl”.
final _grainProduct = RegExp(
  r'\b(?:with|using|featuring|including|and) ([a-z]+)[ -]+(rice|tortillas?)\b',
);
final _ingredientWords = {
  for (final dish in conversationRecipes)
    for (final name in dish.allIngredients) ..._words(name),
};
final _products = {
  for (final dish in conversationRecipes)
    dish.id: {
      ...dish.allIngredients,
      if (dish.allIngredients.contains('pepper')) 'black pepper',
      if (dish.allIngredients.contains('vegetable broth')) 'vegetable stock',
      if (dish.id == 'chat-garlic-spaghetti') 'oil sauce',
      if (dish.id == 'local-tomato-spinach-pasta') 'tomato sauce',
      if (dish.id == 'local-creamy-chicken-pasta') ...{
        'milk sauce',
        'cheese sauce',
      },
    },
};

bool _matchesProducts(String input, String id) {
  for (final match in [
    ..._productPair.allMatches(input),
    ..._grainProduct.allMatches(input),
  ]) {
    final first = match[1]!;
    final last = _forms[match[2]] ?? match[2]!;
    if (!_ingredientWords.contains(_forms[first] ?? first)) continue;
    if (!_products[id]!.contains('$first $last')) return false;
  }
  return true;
}

String? describedDish(String input) {
  if (input.length > 160) return null;
  // The dish after "serve with" is already chosen. The user wants a side.
  if (RegExp(r'\b(?:serve|pair|eat|go) (?:alongside|with)\b').hasMatch(input)) {
    return null;
  }
  if (RegExp(
    r'\bone\b(?![ -](?:pan|more time|step at a time$)\b)',
  ).hasMatch(input)) {
    return null;
  }
  final request = input
      .replaceFirst(_lead, '')
      .replaceFirstMapped(
        RegExp(
          r'^how (?:would|do|could) you explain (.+) to '
          '$_newCook'
          r'$',
        ),
        (m) => 'show me ${m[1]}',
      )
      .replaceFirstMapped(_ready, (m) => 'show me ${m[1]}')
      .replaceFirstMapped(_firstAttempt, (m) => 'show me how to make ${m[1]}')
      .replaceFirst(_instruction, 'show me ')
      .replaceFirst(_learner, 'show me ')
      .replaceFirst(_overview, 'show me ')
      .replaceFirst(
        RegExp(
          r'[.,] how (?:do|can|should) (?:i|we) (?:make|cook|prepare) (?:it|that|this|these|those|them)$',
        ),
        '',
      )
      // Treat an opening preference as another requested ingredient.
      .replaceFirstMapped(
        RegExp(
          r'^(?:i|we) (?:like|love) ([a-z ]+)\. (?:can|could|may) (?:i|we) (?:see|have|get) (.+)$',
        ),
        (m) => 'show me ${m[2]} with ${m[1]}',
      )
      .replaceFirstMapped(
        RegExp(
          r"^(?:(?:i|we) have|(?:i|we)'ve got) ([a-z ,&-]+?)"
          r"(?: and (?:want to (?:turn them into|put them on)|want|fancy) |"
          r"[.,] (?:(?:how (?:do|can)|can|could) (?:i|we)) (?:turn (?:it|them) into|put (?:it|them) on) )",
        ),
        (m) => 'make ${m[1]} into ',
      )
      .replaceFirstMapped(
        RegExp(
          r'^(?:i|we) have ([a-z ,&-]+)[.,] (?:what can (?:i|we) (?:make|cook|put together)|(?:can|could) you suggest a (?:dish|meal|recipe))$',
        ),
        (match) => 'what can we make from ${match[1]}',
      )
      .replaceFirst(
        RegExp(r' sounds good(?= for (?:brunch|lunch|dinner|breakfast)$)'),
        '',
      );
  final text = request.replaceFirst(_opening, '');
  if (text == request &&
      !_frame.hasMatch(request) &&
      !request.endsWith(' sounds good')) {
    return null;
  }
  final subject = text
      .replaceFirst(_methodIntro, '')
      .replaceFirst(RegExp(r'^(?:how to )?put (?=.+ together(?: |$))'), '')
      .replaceFirst(_preparation, '')
      .replaceFirst(RegExp(r'^to (?=roast )'), '')
      .replaceFirst(
        RegExp(r'^folding (?:up )?(?=(?:an? )?(?:vegetable )?omelet)'),
        'folded ',
      )
      .replaceFirst(RegExp(r'\bon the same tray\b'), 'on a single tray')
      .replaceFirst(RegExp(r'\ba soup from\b'), 'soup with')
      .replaceFirst(RegExp(r'\bfrom (?=(?:canned|tinned) )'), 'with ')
      .replaceFirst(RegExp(r'\. how (?:do|would) you put it together$'), '')
      .replaceFirst(
        RegExp(r'[.,] (?:any suggestions|what (?:do|would) you suggest)$'),
        '',
      )
      // Keep the operation itself. Only a blended dish can accept it.
      .replaceFirst(RegExp(r'^(?:to )?blend (?:up )?'), 'blend ')
      .replaceFirst(RegExp(r'\bin the same pan\b'), 'in a single pan')
      .replaceFirst(RegExp(r'^(?:my|our|your) '), '')
      .replaceFirst(RegExp(r'^a slice of (?=(?:avocado )?toast\b)'), '')
      .replaceFirst(RegExp(r'^(?:a )?(?:bag|pot) of '), '')
      .replaceFirst(RegExp(r' (?:i|we) can put together$'), '')
      .replaceFirst(RegExp(r",? what(?:'s| is) your method$"), '')
      .replaceFirst(RegExp(r' sounds good$'), '')
      .replaceFirst(
        RegExp(
          r' (?:from start to finish|one step at a time|step by step|and need a recipe)$',
        ),
        '',
      )
      .replaceFirst(
        RegExp(
          r' for (?:(?:my|our) )?(?:lunch|dinner|supper|breakfast|brunch)(?: tonight| today| tomorrow)?$',
        ),
        '',
      )
      .replaceFirst(
        RegExp(r' (?:i|we) (?:can|could) (?:make|cook) at home$'),
        '',
      )
      .replaceFirst(_closing, '')
      .replaceFirst(RegExp(r' in it$'), '')
      .replaceAll(RegExp(r'\bgarbanzo beans?\b'), 'chickpea')
      .replaceAll(RegExp(r'\bsesame paste\b'), 'tahini')
      .replaceAll(RegExp(r'\bblack pepper\b'), 'pepper')
      .replaceAll(RegExp(r'\bfreshly cooked rice\b'), 'rice')
      .replaceAll(RegExp(r'\bold[ -]fashioned oats\b'), 'rolled oats')
      .replaceAll(RegExp(r'\bvegetable stock\b'), 'vegetable broth')
      .replaceAll(
        RegExp(r'\b(?:spaghetti )?aglio e olio\b'),
        'garlic olive oil spaghetti',
      )
      .replaceAll(RegExp(r'\blemon juice\b'), 'lemon')
      .replaceAll(
        RegExp(
          r'\b(?:a squeeze of|a bed of|a bit of|made with|made using|made from|from scratch|'
          r'(?:method|instructions|directions|steps|recipe) for (?:making|preparing|cooking|turning)|'
          r'ingredients and steps|to make|finished with|as a(?= soup)|from(?= [a-z]+(?: and |,|$)))\b',
        ),
        ' ',
      )
      .replaceAll(_frame, ' ')
      .replaceAll(_links, ' ')
      .trim();
  if (!RegExp(r'^[a-z ,&-]+$').hasMatch(subject)) return null;
  // A canned product must match the whole ingredient. A recipe listing
  // tomatoes and canned chickpeas cannot stand in for canned tomatoes.
  if (RegExp(
    r'\b(?:canned|tinned)\b(?! (?:chickpeas?|black beans?|tuna)\b)',
  ).hasMatch(subject)) {
    return null;
  }
  final parts = _words(subject);
  String? result;
  for (final entry in _signatures.entries) {
    if (!entry.value.any(parts.containsAll)) continue;
    if (_allowed[entry.key]?.containsAll(parts) != true) continue;
    if (!_matchesProducts(input, entry.key)) continue;
    if (result != null) return null;
    result = entry.key;
  }
  return result;
}
