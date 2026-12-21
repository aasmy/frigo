import '../../core/models/user_preferences.dart';
import '../../core/services/recipes/recipe_diet.dart';
import 'english_request.dart';
import 'qualitative_reply.dart';

/// Ingredient references only. Full recipes use their live ingredient list.
/// Never infer a method, yield or nutrient value from a style of dish.
enum IngredientGuide {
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
    r'^(?:(?:what|which) (?:are|is) |(?:name|list|show me|tell me|give me|show us|give us) )?'
    r'(?:(?:a|the) list of )?(?:the )?'
    r'(?:(?:main|common|key|usual|typical|basic|essential|core|traditional|primary) )?'
    r"(?:ingredients?|ingredient list) (?:(?:that )?(?:i|we)(?:'d| would)? need |needed |that )?"
    r'(?:to (?:make|prepare|bake)|for|of|in|go into|used in) (.+)$',
  );
  static final _need = RegExp(
    r"^(?:what(?:'s| is) in|what goes (?:in|into)|what (?:ingredients? )?(?:do|will|would) "
    r'(?:i|we) need (?:for|to (?:make|prepare|bake))) (.+)$',
  );
  static final _made = RegExp(
    r"^what(?: is|'s) (.+) (?:made (?:of|from|with)|made up of)$|"
    r'^which ingredients does (.+?) (?:usually |typically )?(?:consist of|contain|include)$',
  );

  static String? subject(String question) {
    if (question.length > 160) return null;
    final text = englishRequest(
      question,
    ).replaceFirst(RegExp(r'^(?:can|could|would|will) you (?:please )?'), '');
    final made = _made.firstMatch(text);
    final subject =
        _list.firstMatch(text)?[1] ??
        _need.firstMatch(text)?[1] ??
        made?[1] ??
        made?[2];
    return subject
        ?.replaceFirst(RegExp(r'^(?:an?|the|your) '), '')
        .replaceFirst(
          RegExp(
            r'^(?:best|basic|classic|simple|traditional|homemade|home-made) ',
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
      if (this == margherita || this == greek) 'dairy, milk',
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
