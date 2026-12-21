import '../../core/models/user_preferences.dart';
import '../../core/services/recipes/recipe_diet.dart';
import 'english_request.dart';
import 'qualitative_reply.dart';

/// Ingredient references only. Full recipes use their live ingredient list.
/// Never infer a method, yield or nutrient value from a style of dish.
enum IngredientGuide {
  // https://www.kingarthurbaking.com/recipes/naturally-leavened-sourdough-bread-recipe
  sourdough(
    'Naturally leavened sourdough bread',
    'active sourdough starter, wheat flour, water and salt',
    [
      'sourdough',
      'sourdough bread',
      'loaf of sourdough',
      'loaf of sourdough bread',
    ],
  ),
  // https://www.bbcgoodfood.com/recipes/white-sauce
  whiteSauce('Béchamel sauce', 'butter, wheat flour and milk', [
    'bechamel',
    'béchamel',
    'bechamel sauce',
    'béchamel sauce',
    'white sauce',
  ]),
  // https://www.bbcgoodfood.com/recipes/chantilly-cream
  chantilly('Chantilly cream', 'whipping cream, vanilla and sugar', [
    'chantilly cream',
    'creme chantilly',
    'crème chantilly',
  ]),
  // https://www.bbcgoodfood.com/howto/guide/what-is-a-full-english-breakfast
  breakfast(
    'A full English breakfast',
    'eggs, bacon, sausages, baked beans, mushrooms, tomatoes and toast',
    ['full english breakfast', 'full english', 'english fry-up'],
  ),
  // https://www.kingarthurbaking.com/recipes/chewy-chocolate-chip-cookies-recipe
  cookies(
    'Chocolate chip cookie dough',
    'wheat flour, butter, sugar, eggs, vanilla, baking soda, salt and chocolate chips',
    [
      'chocolate chip cookies',
      'chocolate chip cookie',
      'chocolate chip cookie dough',
      'cookies',
    ],
  ),
  // https://www.foodnetwork.com/recipes/classic-deviled-eggs-recipe-1911032
  deviled(
    'A deviled egg filling',
    'hard-boiled egg yolks, mayonnaise, mustard, salt, pepper and paprika',
    [
      'deviled eggs',
      'devilled eggs',
      'deviled egg filling',
      'devilled egg filling',
    ],
  ),
  // https://www.themediterraneandish.com/traditional-greek-salad-recipe/
  greek(
    'Greek salad',
    'tomatoes, cucumber, green bell pepper, red onion, olives, feta cheese, olive oil and oregano',
    ['greek salad', 'horiatiki'],
  ),
  // https://feelgoodfoodie.net/recipe/traditional-lebanese-tabbouleh-salad/
  tabbouleh(
    'Lebanese tabbouleh',
    'parsley, tomatoes, fine bulgur wheat, green onions, mint, lemon juice, olive oil, salt and pepper',
    ['tabbouleh', 'tabouli', 'tabouleh'],
  ),
  // https://www.kingarthurbaking.com/recipes/everyday-french-loaf-recipe
  bread('Basic yeast bread', 'wheat flour, water, yeast and salt', [
    'bread',
    'loaf of bread',
    'yeast bread',
    'white bread',
  ]),
  // https://www.italia.it/en/campania/naples/things-to-do/pizza
  dough('Pizza dough', 'wheat flour, water, yeast and salt', [
    'pizza dough',
    'pizza crust',
    'pizza base',
  ]),
  // https://www.jamieoliver.com/inspiration/pizza-party/
  margherita(
    'Margherita pizza',
    'pizza dough, tomato sauce, mozzarella cheese and fresh basil',
    [
      'margherita pizza',
      'pizza margherita',
      'margarita pizza',
      'pizza margarita',
    ],
  ),
  // https://www.jamieoliver.com/recipes/vegetables/the-quickest-tomato-sauce/
  sauce('Italian tomato sauce', 'tomatoes, olive oil, garlic and basil', [
    'italian tomato sauce',
    'tomato sauce',
  ]);

  const IngredientGuide(this.title, this.foods, this.names);
  final String title;
  final String foods;
  final List<String> names;

  static final _list = RegExp(
    r'^(?:(?:what|which) (?:(?:are|is) )?|(?:name|list|show me|tell me|give me|show us|give us) )?'
    r'(?:(?:a|the) list of )?(?:the |some )?'
    r'(?:(?:main|common|key|usual|typical|basic|essential|core|traditional|primary) )?'
    r"(?:ingredients?|ingredient list) (?:(?:that )?(?:i|we)(?:'d| would)? need |needed |that )?"
    r'(?:to (?:make|prepare|bake)|for|of|in|go into|(?:are )?used in) (.+)$',
  );
  static final _need = RegExp(
    r"^(?:what(?:'s| is) in|what goes (?:in|into)|(?:what|which) (?:ingredients? )?(?:do|will|would) "
    r'(?:i|we) need (?:for|to (?:make|prepare|bake))) (.+)$',
  );
  static final _made = RegExp(
    r"^what(?: is|'s) (.+) (?:made (?:of|from|with)|made up of)$|"
    r'^which ingredients does (.+?) (?:usually |typically )?(?:consist of|contain|include)$',
  );

  static final _opening = RegExp(
    r"^(?:i(?:'d like| would like| want) to know |i need |how about |"
    r"tell me |explain |describe |(?:can|could|may) i (?:get|have) |(?:give|show) me )",
  );
  static final _details = RegExp(
    r'^(?:what are |which are )?(?:(?:a|the) (?:short |quick )?(?:list|rundown|breakdown|names|set) of )?(?:the )?'
    r'(?:(?:typical|basic|normal|usual|main|key|common) )?'
    r'(?:ingredients|components|ingredient list) (?:in|for|of|behind|found in) (.+)$',
  );
  static final _composition = RegExp(
    r"^(?:what(?:'s| is) (?:in|inside)|what (?:goes|go) (?:in|into|inside|on)|"
    r"what (?:do (?:you|people|cooks) put (?:in|into)|makes up)|"
    r"(?:what|which) (?:are the )?(?:items|ingredients|things|components) (?:that )?(?:go (?:in|into|on)|make up|are in)|"
    r"what ingredients (?:i|we)(?:'d| would| will) need for) (.+)$",
  );
  static final _reverse = RegExp(
    r'^for (.+?), what ingredients (?:do|will|would) (?:i|we) need$|'
    r'^what does (.+?) (?:contain|include|consist of)$|'
    r'^what (.+?) is made (?:of|from|with)$',
  );

  // Consume just the question frame. Require the entire remainder to
  // identify a guide so "bread pudding" cannot become "bread".
  static String? _conversational(String input) {
    final text = input
        .replaceFirst(_opening, '')
        .replaceFirst(
          RegExp(
            r'^(?:a|the) (?:quick |short )?(?:breakdown|rundown|list) of (?=what)',
          ),
          '',
        )
        .replaceFirst(
          RegExp(r'\b(?:typically|normally|usually|generally) '),
          '',
        );
    final reverse = _reverse.firstMatch(text);
    final raw =
        _details.firstMatch(text)?[1] ??
        _composition.firstMatch(text)?[1] ??
        reverse?[1] ??
        reverse?[2] ??
        reverse?[3] ??
        _list.firstMatch(text)?[1] ??
        _need.firstMatch(text)?[1];
    final name = raw
        ?.replaceFirst(RegExp(r'^(?:making|baking|preparing) '), '')
        .replaceFirst(RegExp(r'^(?:an?|the|their|your) '), '')
        .replaceFirst(
          RegExp(
            r'^(?:(?:classic|traditional|basic|plain|typical|simple|homemade|regular|everyday) ){1,2}',
          ),
          '',
        )
        .replaceFirst(RegExp(r' recipe$'), '');
    return lookup(name) == null ? null : name;
  }

  static String? subject(String question) {
    if (question.length > 160) return null;
    final text = englishRequest(
      question,
    ).replaceFirst(RegExp(r'^(?:can|could|would|will) you (?:please )?'), '');
    final made = _made.firstMatch(text);
    final conversational = _conversational(text);
    if (conversational != null) return conversational;
    final subject =
        _list.firstMatch(text)?[1] ??
        _need.firstMatch(text)?[1] ??
        made?[1] ??
        made?[2];
    return subject
        ?.replaceFirst(RegExp(r'^(?:making|baking|preparing) '), '')
        .replaceFirst(RegExp(r'^(?:an?|the|your) '), '')
        .replaceFirst(RegExp(r'\bsour dough\b'), 'sourdough')
        .replaceFirst(
          RegExp(
            r'^(?:best|basic|classic|simple|traditional|homemade|home-made|ordinary|plain|typical) ',
          ),
          '',
        )
        .replaceFirst(RegExp(r' recipe$'), '');
  }

  static IngredientGuide? lookup(String? subject) {
    if (subject == null) return null;
    final key = subject
        .replaceFirst(RegExp(r'^lebanese (?=tab)'), '')
        .replaceFirst(RegExp(r'(?<=tabbouleh|tabouli|tabouleh) salad$'), '')
        .replaceFirst(RegExp(r' besides the dough$'), '');
    for (final guide in values) {
      if (!guide.names.contains(key)) continue;
      if (subject.endsWith(' besides the dough') && guide != margherita) {
        return null;
      }
      return guide;
    }
    return null;
  }

  String? answer(UserPreferences preferences, {required bool toppings}) {
    final check = [
      title,
      foods,
      if (this == margherita) 'wheat flour, yeast, tomatoes',
      if (const {
        margherita,
        greek,
        cookies,
        whiteSauce,
        chantilly,
        breakfast,
      }.contains(this))
        'dairy, milk',
      if (this == breakfast) 'pork, bread, wheat flour, butter',
      if (this == deviled) 'eggs, mayo',
      if (this == sourdough) 'yeast',
      if (const {sourdough, whiteSauce, cookies, breakfast}.contains(this))
        'gluten',
      if (this == margherita ||
          this == bread ||
          this == dough ||
          this == tabbouleh)
        'gluten',
    ].join(', ');
    if (!RecipeDiet.allows(
      check,
      diet: preferences.diet,
      exclude: preferences.excludedIngredients,
    )) {
      return 'This version doesn’t match your food preferences. Try another dish.';
    }
    final answer = toppings && this == margherita
        ? 'Common Margherita toppings include ${foods.substring(foods.indexOf(', ') + 2)}.'
        : '$title commonly includes $foods.';
    return hasUnverifiedQuantity(answer) ? null : answer;
  }
}
