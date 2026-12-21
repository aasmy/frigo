import '../../core/models/enums.dart';
import '../../core/models/inventory_item.dart';
import '../../core/models/recipe.dart';
import '../../core/models/user_preferences.dart';
import '../../core/services/ai/chat_recipes.dart';
import '../../core/services/recipes/ingredients.dart';
import 'dish_description.dart';
import 'english_request.dart';
import 'local_question_guide.dart';
import 'meal_filters.dart';
import 'meal_stock.dart';
import 'method_style.dart';
import 'qualitative_reply.dart';
import 'recipe_products.dart';
import 'recipe_sharing.dart';
import 'recipe_swap.dart';
import 'specialist_preview.dart';

part 'meal_choices.dart';
part 'recipe_follow_up.dart';

enum _Detail {
  stock,
  missing,
  purchase,
  available,
  listed,
  method,
  cooking,
  equipment,
  ingredients,
  fruit,
  remaining,
  ingredient,
}

class MealDetail {
  const MealDetail._(this._kind, {this.food, this.stock, this.dish});
  final MealStock? stock;
  final String? dish;
  final _Detail _kind;
  final String? food;
}

/// Remember the requested ingredients, never a snapshot of the fridge.
class MealRequest {
  const MealRequest._(
    this.foods,
    this.dinner,
    this.shown, {
    this.dishId,
    this.fromScratch = false,
    this.useFirst = const {},
    this.filters = const MealFilters(),
  });
  final Set<String> useFirst;
  final MealFilters filters;
  final String? dishId;
  final bool fromScratch;
  bool get includeUnmatched =>
      dishId != null || foods.isNotEmpty || filters.specific;
  final List<String> foods;
  final bool dinner;
  final Set<String> shown;

  // Resolve a complete title or an explicit reference to the last meal.
  // Never fall back to the previous dish after an unrecognized name.
  static String? resolveTitle(String name, MealRequest? previous) {
    if (const {
      'it',
      'this',
      'that',
      'this dish',
      'that recipe',
      'this recipe',
      'that dish',
    }.contains(name)) {
      return previous?.shown.lastOrNull;
    }
    final title = name
        .replaceFirst(RegExp(r'^(?:a|an|the|my|your) '), '')
        .replaceFirst(RegExp(r'^recipe for (?:an? |the )?'), '')
        .replaceFirst(RegExp(r' recipe$'), '');
    return _titles[_titleKey(title)];
  }

  static const _count =
      r'(?:\d+|one|two|three|four|five|six|seven|eight|nine|ten)';
  static const _guests = r'(?:people|servings?|guests?|adults?|portions?)';
  static final _quantitySubjects = [
    RegExp(
      r'^how many (?:people|servings|portions|guests|adults|plates) '
      r'(?:can|does|do|will|would|could) (.+?) (?:serve|feed|make|yield|provide)$',
    ),
    RegExp(
      r'^(?:can|does|do|will|would|could) (.+?) (?:feed|serve) '
      '(?:a (?:family|group) of )?$_count(?: $_guests)?'
      r'$',
    ),
    RegExp(
      r'^how many (?:people|servings|portions|guests|adults|plates) '
      r'.+? (?:from|with) (.+)$',
    ),
    RegExp(r'^.+? (?:for|to (?:make|prepare|cook)) (.+)$'),
  ];

  /// A limitation on servings or amounts can refer to a different dish.
  /// Retain context only for a full matching title or a clear follow-up.
  static MealRequest? quantityTarget(String question, MealRequest? previous) {
    if (question.length > 180) return null;
    final text = englishRequest(question)
        .replaceFirst(RegExp(r' (?:tonight|today|tomorrow)$'), '')
        .replaceFirst(RegExp(r' for (?:dinner|lunch|breakfast)$'), '')
        .replaceFirst(
          RegExp(
            ' for $_count $_guests'
            r'$',
          ),
          '',
        );
    for (final pattern in _quantitySubjects) {
      final name = pattern.firstMatch(text)?[1];
      if (name == null) continue;
      if (const {
        'the recipe',
        'the dish',
        'the meal',
        'the sauce',
      }.contains(name)) {
        return previous;
      }
      final id =
          resolveTitle(name, previous) ??
          resolveTitle(name.replaceFirst(RegExp(r'^(?:this|that) '), ''), null);
      if (id == null) return null;
      return previous?.shown.lastOrNull == id
          ? previous
          : MealRequest.selected(id, const MealFilters());
    }
    if (RegExp(
      r'^(?:(?:can|could|would) you )?(?:double|halve|triple|scale) '
      r'(?:(?:the|these|those) )?(?:recipe|ingredients|quantities|amounts)$|'
      r'^how (?:much|many) [a-z ]{1,42} (?:should (?:i|we) (?:add|use|save)|'
      r'do (?:i|we) need|does (?:this|that|it) (?:need|use))$|'
      r'^how many (?:servings|portions|people|guests|plates)$',
    ).hasMatch(text)) {
      return previous;
    }
    return null;
  }

  factory MealRequest.selected(String id, MealFilters filters) =>
      MealRequest._([], false, {id}, dishId: id, filters: filters);

  bool get checksDoneness =>
      shown.isNotEmpty &&
      conversationRecipes.any(
        (dish) =>
            dish.id == shown.last &&
            dish.coreIngredients.any(
              const {
                'chicken breast',
                'chicken thighs',
                'salmon',
                'eggs',
              }.contains,
            ),
      );

  // Only accept a complete catalog title. Matching part of a title could
  // silently drop a qualification such as "without cheese".
  static String _titleKey(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'\s*&\s*'), ' and ')
      .replaceAll('-', ' ')
      .replaceAll(RegExp(r'\bomelet\b'), 'omelette')
      .replaceAll(RegExp(r'\byoghurt\b'), 'yogurt');

  static final _titles = {
    for (final recipe in conversationRecipes)
      _titleKey(recipe.title): recipe.id,
    'roast chicken and vegetables': 'local-one-pan-chicken-vegetables',
    'avocado toast with egg': 'local-avocado-egg-toast',
    'avocado toast with eggs': 'local-avocado-egg-toast',
    'avocado and egg toast': 'local-avocado-egg-toast',
    'salmon and rice bowl': 'local-salmon-rice-bowl',
    'lentil soup': 'chat-red-lentil-soup',
    'garbanzo bean salad': 'chat-chickpea-salad',
  };
  static final _method = RegExp(
    r"^(?:how (?:do|can|should) (?:you|i|we) |how to |help (?:me|us) (?:to )?|"
    r"(?:could|can|may) (?:i|we) |"
    r"(?:(?:i|we)(?:'d like| would like| want)) to )?(?:make|cook|prepare) |"
    r"^(?:walk (?:me|us) through|(?:(?:i|we)(?: want| need|'d love|'d like| would like) |give (?:me|us) )?(?:a |the |your )?(?:recipe|steps|instructions|method|directions) for) "
    r"(?:(?:making|preparing|cooking) )?",
  );

  // Parse a meal noun and the relation to its ingredients together. Keep
  // every word after the relation for matching, including extra constraints.
  // Meal type and exclusions are recorded before reducing the opening.
  static final _mealWith = RegExp(
    r"^(?:(?:what(?:'s| is) for|(?:is|are) there|give (?:me|us)|got|"
    r"suggest|recommend|(?:i|we)(?: need| want|'d (?:like|love)| would like)) )?"
    r"(?:(?:a|an|any|some) )?(?:meal|dish|recipes?|breakfast|dinner)(?: ideas?| recipes?)? "
    r"(?:featuring|(?:that|which) (?:uses?|includes?|contains?|calls? for)|"
    r"(?:(?:that )?(?:i|we) (?:can|could) (?:make|cook|prepare) )?"
    r"(?:(?:made )?with|using|from)) (.+)$",
  );

  // Keep a requested dish type as a constraint alongside the ingredients.
  static final _kind = RegExp(
    r"^(?:(?:got|suggest|recommend|(?:is|are) there|(?:i|we)(?: need| want|'d (?:like|love)| would like)) )?"
    r"(?:(?:a|an|any|some) )?(omelet(?:te)?|breakfast bowls?|(?:tomato |creamy )?pasta|fish|salmon|chicken)"
    r"(?: recipes?| dish)? "
    r"(?:(?:made )?with|using|featuring|(?:that|which) (?:uses?|includes?|contains?)) (.+)$",
  );

  static final _suggest = RegExp(
    r'^(?:what (?:can|should|could) (?:i|we) (?:cook|make)|'
    r'what can (?:i|we) do|(?:give me |suggest |recommend )?(?:a |some |any )?(?:dinner|meal|recipe) ideas?|'
    r'(?:any )?(?:meal |recipe |dinner )?suggestions|'
    r"(?:(?:give me|suggest|recommend|(?:i|we)(?: need| want|'d like| would like)|make) )?"
    r'(?:a (?:recipe|dinner|meal|dish|breakfast)|something)|recipe|breakfast(?: ideas?)?)'
    r'(?: (?:for dinner|tonight))?(?: (?:with|using|for|from) (.+))?$',
  );
  static final _intro = RegExp(
    r"^(?:(?:i|we)(?: have|'ve got)|got) (.+?)[,.?!]? "
    r"(?:any (?:meal|recipe|dinner) ideas|what (?:can|could|should) (?:we|i) (?:make|cook)"
    r"(?: with (?:that|these|those|them))?)$",
  );
  static final _withMore = RegExp(
    r"^(?:(?:i|we)(?: have|'ve got)|got) (.+?)[,.?!] "
    r"(?:any (?:meal|recipe|dinner) ideas|what (?:can|could|should) (?:we|i) (?:make|cook)) "
    r"(?:using|with) (?:it|those|these|them|that) (?:and|plus) (.+)$",
  );
  static final _useUp = RegExp(
    r'^(?:(?:help (?:me|us)|i need to|we need to|how (?:can|do) (?:i|we)) use up|'
    r'(?:any )?ideas (?:with|for using up|for|using)) (.+)$',
  );
  static final _prefix = RegExp(
    r'^(?:(?:a |an |some |my |our )?(?:bunch|bag|handful|pack|carton|head|bit|pinch|dash|sprinkle) of |'
    r'a little (?:bit of )?|some |my |our |a |an |those |these |the )',
  );
  static final _next = RegExp(
    r'^(?:(?:do you have |suggest |give me )?another(?: one| idea| recipe| dish| meal)?|'
    r'something else|what else|any other (?:ideas|recipes)|next)'
    r'(?: (?:using|with) (?:both|those|these|the same ingredients))?$',
  );
  static final _check = RegExp(
    r"^(?:what(?:'s| is| else is) (?:still )?missing|(?:which ingredients|what) (?:am i|are we) (?:still )?missing|"
    r"(?:is there )?anything (?:else |still )?missing|"
    r"do (?:i|we) have (?:everything(?: (?:i|we) need)?|all (?:the )?ingredients))"
    r"(?: for (?:it|this|that|this recipe|that recipe))?$",
  );
  static final _shoppingForMeal = RegExp(
    r'^(?:what|which) (?:groceries|ingredients|items) are (?:still )?missing for (?:it|this recipe)$|'
    r'^(?:do|will|would) (?:i|we) (?:still )?(?:need|have) to (?:shop for|buy|pick up|get) anything (?:for|to make) (?:it|this recipe)$|'
    r'^(?:(?:what|which) (?:(?:other )?(?:groceries|ingredients) |else )?(?:do|will|would)|(?:is there )?anything(?: else)?) (?:i|we) (?:still )?'
    r'(?:need(?: to (?:buy|get|pick up))?|have (?:left )?to (?:buy|get|pick up)) (?:for|to make) '
    r'(?:it|(?:this|that)(?: dish| recipe| meal| one)?|the (?:dish|recipe|meal))$',
  );
  static final _toBuy = RegExp(
    r'^(?:what|which) (?:ingredients|groceries|items) (?:do|will|would) (?:i|we) (?:still )?(?:need|have) to (?:buy|get|pick up) (?:at|from) (?:the )?(?:shop|store|supermarket)$|'
    r'^what(?: else)? should (?:i|we) (?:still )?(?:put on|add to) (?:my|the|our) (?:shopping |grocery )?list for (?:it|this recipe)$|'
    r'^(?:(?:what|which)(?: ingredients| groceries| else)? (?:should|must) (?:i|we) '
    r'(?:buy|get|pick up) (?:for|to make) (?:it|this|that|the)(?: dish| recipe| meal)?|'
    r'which (?:of (?:the|these|those) )?ingredients are (?:still )?missing(?: from (?:my|the|our) kitchen)?)$',
  );

  static final _listed = RegExp(
    r"^(?:(?:are (?:any|all) of |do (?:i|we) (?:already )?have (?:any |all )?of |"
    r"(?:did|have) (?:i|we) (?:already )?(?:put|add(?:ed)?) (?:any |all )?of )"
    r"(?:the|these|those) (?:other )?ingredients(?: for (?:it|this recipe))? (?:already )?(?:on|to) "
    r"(?:the|my|our) (?:shopping |grocery )?list(?: already)?)$|"
    r"^(?:which (?:of (?:those|them|these)(?: items| ingredients)?|ingredients(?: for (?:it|this|that)(?: recipe| dish| meal)?)?|items) "
    r"(?:are (?:already )?on|have (?:i|we) (?:already )?(?:put on|added to))|what(?:'s| is) (?:already )?on|"
    r"do (?:i|we) (?:already )?have (?:any |all )?of (?:those|these|the) ingredients on|"
    r"(?:did|have) (?:i|we) (?:already )?(?:put|add(?:ed)?) (?:any |all )?(?:of )?(?:those|these|the) ingredients (?:on|to)) "
    r"(?:my|our|the) (?:(?:shopping|grocery) )?list(?: already)?(?: for (?:it|(?:this|that)(?: recipe| dish| meal)?))?$",
  );
  static final _listedFood = RegExp(
    r'^(?:are|is) (?:there )?(?:any |some )?([a-z]+(?: [a-z]+){0,2}?) (?:already )?on '
    r'(?:my|our|the) (?:shopping |grocery )?list(?: already)? for (?:it|this recipe)$',
  );
  static const _whereSaved = r'(?:in (?:my|the|our) kitchen|on hand|at home)';
  static final _available = RegExp(
    r'^(?:(?:what|which)(?: of (?:these|those|them))?(?: ingredients| things)?'
    r'(?: for (?:it|this|that)(?: dish| meal| recipe)?)? '
    r'(?:(?:do (?:i|we) (?:already )?have|have (?:i|we) (?:already )?got)'
    '(?: $_whereSaved)?|(?:is|are) (?:already )?$_whereSaved)'
    r'|is any of (?:it|that|this) on hand)(?: already)?(?: for (?:it|that|this)(?: recipe| meal| dish)?)?$',
  );
  // Steps and ingredients share the same request forms and dish references.
  static final _section = RegExp(
    r"^(?:(?:show|give|tell|read)(?: me| us)? |repeat |list |walk (?:me|us) through |"
    r"(?:(?:can|could|may) (?:i|we) (?:just )?|let (?:me|us) )?(?:see|have|get|go back to|return to|run through|go through) |what(?: are| is|'s) )?"
    r"(?:(?:only|just) )?(?:the |that |those |all (?:of )?the )?(ingredients|everything (?:we|i) need|"
    r"first step|(?:cooking )?(?:directions|instructions|steps|method))"
    r"(?: for (?:it|that|this|the|those|these)(?: (recipe|meal|dish|one|(?:breakfast )?bowl|breakfast|pasta|toast|"
    '$recipeReferences'
    r"|omelet(?:te)?))?)?(?: again)?$",
  );
  static final _methodSubject = RegExp(
    r'^(?:walk (?:me|us) through (?:making|cooking|preparing)|what (?:do|should) (?:i|we) do with|'
    r'(?:(?:show|tell) (?:me|us)|(?:can|could|may) (?:i|we) see) how to (?:make|cook|prepare)) '
    r'(?:the )?([a-z]+(?: [a-z]+){0,2}?)(?: first| from start to finish| again)?$',
  );
  static final _cookIngredient = RegExp(
    r"^(?:(?:(?:tell|show) (?:me|us) )?how to|how (?:do|can|should) (?:i|we)|what(?:'s| is) the best way to) (?:cook|prepare|make) "
    r'(?:the )?([a-z]+(?: [a-z]+){0,2}?) (?:for|in) (?:it|(?:this|that)(?: dish| meal| recipe| one)?|the (?:dish|meal|recipe))$',
  );
  static final _withIngredients = RegExp(
    r'^(?:(?:tell|show) (?:me|us) what to do|what (?:do|should) (?:i|we) do) with (?:these|those|the) ingredients$',
  );
  static final _fruit = RegExp(
    r'^(?:what|which) fruits? (?:is in|are in|go(?:es)? (?:in|into)|(?:do|will) (?:i|we) need (?:for|to make)) '
    r'(?:it|this|that|(?:this|that|the) ((?:breakfast )?bowl|dish|recipe|meal|toast|breakfast|pasta))$',
  );
  static final _cookSubject =
      r'(?:it|(?:this|that|the)(?: (one|recipe|(?:breakfast |chicken |salmon )?bowl|breakfast|dish|meal|pasta|toast|'
      '$recipeReferences'
      r'|omelet(?:te)?))?)';
  static final _repeatMethod = RegExp(
    r'^(?:walk (?:me|us) through|how (?:do|can|should) (?:i|we) (?:make|prepare|cook)|'
    r'what are the steps to (?:make|prepare|cook)) '
    '$_cookSubject'
    r'(?: again)?$',
  );
  static final _assemble = RegExp(
    r'^(?:(?:show|tell) (?:me|us) how to|(?:can|could|may) (?:i|we) see how to|how (?:do|can|should) (?:i|we)) put '
    '$_cookSubject'
    r' together(?: again)?$',
  );
  static final _componentMethod = RegExp(
    r'^(?:repeat |(?:show|give|tell) (?:me|us) |(?:can|could|may) (?:i|we) see )?'
    r'(?:the )?(?:directions|instructions|steps|method) for (?:the )?'
    r'([a-z]+(?: [a-z]+){0,2}?)(?: in (?:this|that) (?:dish|recipe|meal))?(?: again| instead)?$',
  );
  static final _componentUse = RegExp(
    r'^where (?:does|do) (?:the )?([a-z]+(?: [a-z]+){0,2}) go in (?:this|that) (?:dish|meal|recipe)$',
  );
  static final _purchaseSubject = RegExp(
    ' (?:for|to make) $_cookSubject(?= |\$)',
  );
  static final _purchaseFood = RegExp(
    r'^(?:(?:do|will|would) (?:i|we) (?:still )?(?:need|have) to|should (?:i|we)) '
    r'(?:buy|pick up|get) (?:any |some |an? )?([a-z]+(?: [a-z]+){0,2}) for this recipe$',
  );
  static final _reviewSteps = RegExp(
    r'^(?:(?:(?:can|could|may) (?:i|we) )?go over|show (?:me|us)|repeat) (?:the|that|those|these) '
    r'((?:breakfast )?bowl|pasta|toast|'
    '$recipeReferences'
    r'|omelet(?:te)?) (?:instructions|steps|directions|method)(?: again)?$',
  );
  static final _noCook = RegExp(
    r'^(?:(?:is (?:there )?(?:any )?cooking (?:involved|needed|required)|'
    r'(?:(?:do|would|will) (?:i|we) (?:need|have) to|must (?:i|we)) cook (?:anything|any of (?:it|that|this)))'
    '(?: for $_cookSubject)?|does $_cookSubject'
    r' (?:require|need) (?:any )?cooking)$',
  );
  static final _steps = RegExp(
    r"^(?:how (?:do|can|should) (?:i|we)|(?:show|tell) (?:me|us) how to) (?:(?:make|cook|prepare) (?:it|this|that)|put (?:it|this) together)(?: again)?$",
  );
  static final _ingredients = RegExp(
    r"^(?:list |tell (?:me|us) )?(?:what(?:'s in| is in| goes (?:in|into))|(?:what|which) ingredients (?:go (?:in|into)|are in)) (?:it|this|that|these|those|the)"
    r"(?: (recipe|dish|meal|one|(?:breakfast |rice |salmon )?bowl|pasta|toast|"
    '$recipeReferences'
    r"|omelet(?:te)?))?(?: again)?$",
  );
  static final _namedIngredient = RegExp(
    r'^(?:(?:do|will|would) (?:i|we) need|'
    r'(?:(?:am i|are we) (?:supposed|meant) to|should (?:i|we)) (?:add|include|put)) '
    r'(?:any |some )?([a-z]+(?: [a-z]+){0,2}?) (?:for|to make|in|into|to) '
    '$_cookSubject\$',
  );
  static final _stove = RegExp(
    r'^(?:will|do) (?:i|we) (?:need|have) to (?:turn|switch) (?:the )?(?:stove|oven|hob) on (?:for|to make) '
    '$_cookSubject\$',
  );
  static final _adding = RegExp(
    r'^(?:do (?:i|we) (?:need|have) to|should (?:i|we)) (?:add|put|include) '
    r'(?:any |some )?([a-z]+(?: [a-z]+){0,2}?)(?: (?:to|in|into) (?:it|the (?:pan|bowl|dish|pot)))?$',
  );
  static final _remaining = RegExp(
    r'^(?:(?:(?:what|which) are |(?:list|show me) )?(?:the )?(?:other|remaining) ingredients(?: for (?:it|this|that))?|'
    r'(?:what|which) (?:other|remaining) ingredients does (?:it|(?:this|that)(?: recipe| dish| one| meal)?) (?:need|use|require))$',
  );
  static final _ingredient = RegExp(
    r'^(?:does (?:it|this|that|(?:your|the) recipe) (?:have|need|require|use|include|contain|call for)|do (?:i|we) need) (?:any |some )?([a-z]+(?: [a-z]+){0,2}?)(?: (?:for|in) (?:it|that|this))?(?: too)?$',
  );
  static final _dishUses = RegExp(
    '^does $_cookSubject'
    r' (?:have|need|require|use|include|contain) (?:any |some |an? )?([a-z]+(?: [a-z]+){0,2}?)(?: too)?$',
  );
  static final _inRecipe = RegExp(
    r'^(?:is|are) (?:there )?(?:any |an? )?([a-z]+(?: [a-z]+){0,2}?) '
    r'(?:(?:one of |among )(?:the |its )?ingredients|(?:in|listed for) (?:it|this|that|(?:this|that|the) (dish|recipe|meal|(?:breakfast )?bowl|pasta|toast|'
    '$recipeReferences'
    r'|omelet(?:te)?)))$',
  );

  static String? _namedDish(String? subject) {
    final name = subject?.replaceFirst(RegExp(r'^(?:this|that|the) '), '');
    return const {
          'it',
          'this',
          'that',
          'recipe',
          'meal',
          'dish',
          'one',
        }.contains(name)
        ? null
        : name;
  }

  static final _namedTarget = RegExp(
    r'^(.+?) (?:for|to (?:make|cook|prepare)) ([a-z& -]+?)'
    r'( (?:in|on) (?:my |our |the )?(?:fridge|refrigerator|pantry|cupboard|freezer|counter|kitchen))?'
    r'(?: at home)?(?: tonight| today| this (?:morning|evening)| for (?:dinner|supper|lunch|breakfast))?$',
  );

  static final _contents = RegExp(
    r"^(?:what(?:'s| is| goes) (?:in|into)|(?:which|what) ingredients (?:go|are) (?:in|into)|"
    r"(?:(?:can|could|will|would) you )?list (?:the )?ingredients in) (.+)$",
  );
  static final _callsFor = RegExp(
    r'^what (?:ingredients )?does (.+?) (?:call for|require|include|use)$',
  );
  static const _product = r'(?:any |some |an? )?([a-z]+(?: [a-z]+){0,2}?)';
  static final _usesProduct = RegExp(
    r'^does (.+?) (?:include|use|contain|have|need|require|call for) '
    '$_product'
    r'$',
  );
  static final _needsProduct = RegExp(
    r'^(?:(?:do|will|would) (?:i|we) need|(?:is|are) there(?! .+ for )|is|are) '
    '$_product'
    r' (?:in|for|to (?:make|cook|prepare)|listed for|(?:needed|required) for) (.+)$',
  );

  static ({String title, MealDetail detail})? _contentsTarget(String text) {
    final list = _contents.firstMatch(text) ?? _callsFor.firstMatch(text);
    if (list != null) {
      return (title: list[1]!, detail: const MealDetail._(_Detail.ingredients));
    }
    final uses = _usesProduct.firstMatch(text);
    final match = uses ?? _needsProduct.firstMatch(text);
    if (match == null) return null;
    final food = match[uses == null ? 1 : 2]!;
    final base = food.replaceFirst(RegExp(r'^(?:fresh|regular|dried) '), '');
    if (!MealFilters.recognizes(base) &&
        catalogShoppingName(base) == null &&
        !const {
          'broccoli',
          'broth',
          'stock',
          'sesame oil',
          'peanut oil',
          'dairy',
          'nuts',
          'peanuts',
          'walnuts',
          'almonds',
          'flour',
          'sugar',
          'baking powder',
          'honey',
          'chili flakes',
          'coconut milk',
          'coconut oil',
          'garlic powder',
          'onion powder',
        }.contains(food)) {
      return null;
    }
    return (
      title: match[uses == null ? 2 : 1]!,
      detail: MealDetail._(_Detail.ingredient, food: food),
    );
  }

  /// Route a complete title through the same read-only detail handlers as
  /// a follow-up. A shelf after the title belongs to the inventory question.
  static ({MealRequest meal, MealDetail detail})? namedDetail(
    String question,
    MealRequest? previous,
  ) {
    if (question.length > 160) return null;
    final text = englishRequest(question)
        .replaceFirst(
          RegExp(
            r'^(?:(?:can|could|would|will) you )?(?:show|tell|give) (?:(?:me|us) )?(?:the )?ingredients (?:in|for) (?:your|the) recipe for ',
          ),
          'ingredients for ',
        )
        .replaceFirst(
          RegExp(r'^ingredients for garlic spaghetti$'),
          'ingredients for garlic and olive oil spaghetti',
        )
        .replaceFirst(
          RegExp(r'\b(?:a |the )?home[- ]?made (?=[a-z& -]+ recipe\b)'),
          '',
        )
        .replaceFirst(
          RegExp(r'\b(?:a |the )?list of ingredients for '),
          'the ingredients for ',
        )
        .replaceFirst(
          RegExp(r'^how about (?:the )?ingredients for '),
          'ingredients for ',
        )
        .replaceFirst(
          RegExp(r'^what (?:do|will) (?:i|we) need to make '),
          'ingredients for ',
        );
    final contents = _contentsTarget(text);
    final target = _namedTarget.firstMatch(text);
    MealRequest select(String id) =>
        previous != null && previous.shown.lastOrNull == id
        ? previous
        : MealRequest.selected(id, const MealFilters());
    if (contents != null) {
      final id = resolveTitle(contents.title, null);
      if (id != null) {
        return (meal: select(id), detail: contents.detail);
      }
    }
    if (target == null) return null;
    final id = resolveTitle(target[2]!, null);
    if (id == null) return null;
    final request = target[1]!.replaceFirst(
      RegExp(r'^do you have enough '),
      'do we have enough ',
    );
    final shelf = target[3] ?? '';
    final detail = followUp('$request$shelf for it');
    if (detail == null ||
        !const {
          _Detail.ingredients,
          _Detail.ingredient,
          _Detail.stock,
          _Detail.available,
          _Detail.missing,
          _Detail.purchase,
          _Detail.listed,
        }.contains(detail._kind)) {
      return null;
    }
    return (meal: select(id), detail: detail);
  }

  static MealDetail? followUp(String question) {
    if (question.length > 160) return null;
    final original = englishRequest(question);
    final read = _RecipeFollowUp.read(original);
    if (read != null) return read;
    final text = (localRecipeShare(original) ?? original)
        .replaceFirst(
          RegExp(
            r'\bits (?=ingredients|(?:cooking )?(?:method|steps|instructions))',
          ),
          'the ',
        )
        .replaceFirst(
          RegExp(r'^(?:which|what) ones (?=do (?:i|we) (?:already )?have)'),
          'which ingredients ',
        )
        .replaceFirst(
          RegExp(
            r"^(?:(?:tell|show) (?:me|us) )?what(?:'s| is) (?:still )?missing(?: for (?:it|(?:this|that) (?:dish|meal|recipe)))?$",
          ),
          'what am i missing for this recipe',
        )
        .replaceFirst(
          RegExp(r'^and (?=(?:which|what) (?:ingredients|groceries) )'),
          '',
        )
        .replaceFirst(
          RegExp(r'^(?:(?:can|could|would|will) you (?:please )?|please )'),
          '',
        )
        .replaceFirst(
          RegExp(r' (?:just )?(?:once more|one more time)$'),
          ' again',
        )
        .replaceFirst(
          RegExp(r'\bingredients (?:once more|again) for '),
          'ingredients for ',
        )
        .replaceFirst(
          RegExp(r'\b(?:a |the )?list of ingredients\b'),
          'the ingredients',
        )
        .replaceFirst(
          RegExp(r'^is there (?:an? |the )?(?:ingredient list|ingredients)\b'),
          'show the ingredients',
        )
        .replaceFirst(RegExp(r' at all$'), '')
        .replaceFirst(
          RegExp(r' without (?:the )?(?:steps|method|instructions)$'),
          '',
        )
        .replaceFirstMapped(
          RegExp(r'^(?:show|tell) (?:me|us) what (we|i) have on hand for '),
          (m) => 'what do ${m[1]} have on hand for ',
        )
        .replaceFirst(
          RegExp(r'^walk (?:me|us) through how to '),
          'show me how to ',
        )
        .replaceFirstMapped(
          RegExp(
            r'^((?:show|give|tell) (?:me|us)) (?:only|just) (?:the )?(?=ingredients|instructions|(?:cooking )?steps|directions|method)',
          ),
          (m) => '${m[1]} the ',
        )
        .replaceFirst(
          RegExp(r'\b(?:(?:entire|complete|full) )?ingredient list\b'),
          'ingredients',
        )
        .replaceFirst(
          RegExp(r'^(?:what|which) ingredients do (?:i|we) need(?=$| for )'),
          'ingredients',
        )
        .replaceFirstMapped(
          RegExp(
            r'^(?:(?:can|could|may) (?:i|we) see |tell me )?which ingredients (i|we) (already )?have$',
          ),
          (m) => 'which ingredients do ${m[1]} ${m[2] ?? ''}have',
        )
        .replaceFirst(
          RegExp(r'^which of the ingredients '),
          'which ingredients ',
        )
        .replaceFirst(
          RegExp(r'^what about the ingredients for '),
          'ingredients for ',
        );
    final stock = MealStock.parse(text);
    if (stock != null) {
      return MealDetail._(
        stock.checkShoppingList ? _Detail.missing : _Detail.stock,
        dish: _namedDish(stock.subject),
        stock: stock,
      );
    }
    // Use a common reference only for shopping and stock questions. Keep
    // the original dish so that detail() can reject a different selection.
    final namedIngredients = RegExp(
      r'^which (?:of )?(?:the |this |that )?(omelet(?:te)?|(?:breakfast )?bowl|pasta|toast|'
      '$recipeReferences'
      r') ingredients ',
    ).firstMatch(text);
    if (namedIngredients != null &&
        _listed.hasMatch(
          text.replaceRange(0, namedIngredients.end, 'which ingredients '),
        )) {
      return MealDetail._(_Detail.listed, dish: namedIngredients[1]);
    }
    final purchase = _purchaseSubject.firstMatch(text);
    final dish = _namedDish(purchase?[1]);
    final query = text
        .replaceFirst(
          RegExp(r'^what ingredients (?=(?:am i|are we) missing)'),
          'which ingredients ',
        )
        .replaceFirst(_purchaseSubject, ' for this recipe')
        .replaceFirstMapped(
          RegExp(r'^(?:show|tell) (?:me|us) what (i|we) (?:still )?need to '),
          (m) => 'what do ${m[1]} need to ',
        );
    if (_check.hasMatch(query) ||
        _shoppingForMeal.hasMatch(query) ||
        _toBuy.hasMatch(query)) {
      return MealDetail._(_Detail.missing, dish: dish);
    }
    final purchaseFood = _purchaseFood.firstMatch(query)?[1];
    if (purchaseFood != null &&
        (MealFilters.recognizes(purchaseFood) ||
            catalogShoppingName(purchaseFood) != null)) {
      return MealDetail._(_Detail.purchase, dish: dish, food: purchaseFood);
    }
    if (_available.hasMatch(query) &&
        RegExp(r'\b(?:ingredients|things|of|already|for)\b').hasMatch(query)) {
      return MealDetail._(_Detail.available, dish: dish);
    }
    final listedFood = _listedFood.firstMatch(query)?[1];
    if (listedFood != null &&
        (MealFilters.recognizes(listedFood) ||
            catalogShoppingName(listedFood) != null)) {
      return MealDetail._(_Detail.listed, dish: dish, food: listedFood);
    }
    if (_listed.hasMatch(query) &&
        RegExp(r'\b(?:those|them|these|ingredients|for)\b').hasMatch(query)) {
      return MealDetail._(_Detail.listed, dish: dish);
    }
    final cooking = _noCook.firstMatch(text);
    final stove = _stove.firstMatch(text);
    if (stove != null) {
      return MealDetail._(_Detail.equipment, dish: _namedDish(stove[1]));
    }
    if (cooking != null) {
      return MealDetail._(
        _Detail.cooking,
        dish: _namedDish(cooking[1] ?? cooking[2]),
      );
    }
    final section = _section.firstMatch(
      MethodStyle.removePlainWords(text).replaceFirst(
        RegExp(
          r'^(?:break down|explain|put) (?=(?:the )?(?:steps|method|directions|instructions)\b)',
        ),
        '',
      ),
    );
    if (section != null) {
      final named = _namedDish(section[2]);
      final ingredients =
          section[1] == 'ingredients' || section[1]!.startsWith('everything ');
      return MealDetail._(
        ingredients ? _Detail.ingredients : _Detail.method,
        dish: named,
      );
    }
    if (_steps.hasMatch(text) || _withIngredients.hasMatch(text)) {
      return const MealDetail._(_Detail.method);
    }
    final repeat =
        _repeatMethod.firstMatch(text) ??
        _assemble.firstMatch(text) ??
        _reviewSteps.firstMatch(text);
    if (repeat != null) {
      return MealDetail._(_Detail.method, dish: _namedDish(repeat[1]));
    }
    final component =
        _componentMethod.firstMatch(text) ?? _componentUse.firstMatch(text);
    if (component != null) {
      final name = component[1]!;
      // An explicit recipe change belongs to the full title parser.
      if (_titles.containsKey(_titleKey(name))) return null;
      return MealDetail._(_Detail.method, dish: _namedDish(name));
    }
    final fruit = _fruit.firstMatch(text);
    if (fruit != null) {
      return MealDetail._(_Detail.fruit, dish: _namedDish(fruit[1]));
    }
    final subject =
        _cookIngredient.firstMatch(text)?[1] ??
        _methodSubject.firstMatch(text)?[1];
    if (subject != null) {
      return MealDetail._(_Detail.method, dish: _namedDish(subject));
    }
    final contents = _ingredients.firstMatch(text);
    if (contents != null) {
      return MealDetail._(_Detail.ingredients, dish: _namedDish(contents[1]));
    }
    if (_remaining.hasMatch(text)) return const MealDetail._(_Detail.remaining);
    final needed = _namedIngredient.firstMatch(text);
    if (needed != null) {
      final name = needed[1] == 'ginger' ? 'ginger root' : needed[1]!;
      if (!MealFilters.recognizes(name) && catalogShoppingName(name) == null) {
        return null;
      }
      return MealDetail._(
        _Detail.ingredient,
        food: name,
        dish: _namedDish(needed[2]),
      );
    }
    final member = _inRecipe.firstMatch(text);
    final uses = _dishUses.firstMatch(text);
    final food =
        uses?[2] ??
        _ingredient.firstMatch(text)?[1] ??
        member?[1] ??
        _adding.firstMatch(text)?[1];
    if (food == null ||
        (text.startsWith('do ') && !MealFilters.recognizes(food)) ||
        RegExp(
          r'\b(?:and|or|instead|to|anything|more|how|what|enough)\b',
        ).hasMatch(food)) {
      return null;
    }
    return MealDetail._(
      _Detail.ingredient,
      food: food,
      dish: _namedDish(uses?[1] ?? member?[2]),
    );
  }

  // Reconcile the selected recipe with current groceries and preferences
  // each time. A missing recipe must never select a different dish.
  Recipe? current(List<Recipe> meals, UserPreferences prefs) {
    if (shown.isEmpty) return null;
    final id = shown.last;
    if (englishDish(id, prefs) == null) return null;
    return meals
        .where((meal) => meal.id == id && filters.permits(meal))
        .firstOrNull;
  }

  String detail(
    MealDetail request,
    List<Recipe> meals,
    UserPreferences prefs,
    Set<String> onList,
    Iterable<InventoryItem> inventory, {
    MethodStyle style = MethodStyle.normal,
  }) {
    final recipe = current(meals, prefs);
    if (recipe == null) {
      return 'That recipe no longer matches your preferences. Ask for another idea.';
    }
    final names = recipe.ingredients.map((i) => i.name.toLowerCase());
    final subject = request.dish;
    if (subject != null &&
        !' ${_titleKey(recipe.title)} '.contains(' ${_titleKey(subject)} ') &&
        !(subject == 'breakfast' && MealFilters.canServeForBreakfast(recipe)) &&
        !(subject == 'dip' && dipRecipes.contains(recipe.id)) &&
        !_satisfies(subject, recipeStock(names), recipe.id)) {
      return 'I don’t see that in the selected recipe. Which dish do you mean?';
    }
    switch (request._kind) {
      case _Detail.stock:
        return request.stock!.answer(recipe, inventory);
      case _Detail.method:
        return englishDish(
              recipe.id,
              prefs,
              style: style,
            )?.split('\n\n').last ??
            englishDish(recipe.id, prefs)!.split('\n\n').last;
      case _Detail.equipment:
      case _Detail.cooking:
        final steps = englishDish(recipe.id, prefs)!.split('\n\n').last;
        if (recipe.tags.contains('No cook')) return 'No cooking needed. $steps';
        if (request._kind == _Detail.equipment) return steps;
        return 'Yes, this dish needs cooking. $steps';
      case _Detail.available:
        final saved = recipe.availableIngredients.map(
          (i) => i.name.toLowerCase(),
        );
        return saved.isEmpty
            ? 'I found none of those ingredients in Kitchen.'
            : 'In your kitchen · ${saved.join(', ')}. Check the amounts before you start.';
      case _Detail.ingredients:
        return 'You’ll need ${names.join(', ')}.';
      case _Detail.fruit:
        final fruit = names.where(
          (name) =>
              _satisfies('fruit', {name}) ||
              const {'lime', 'lemon', 'avocado'}.contains(name),
        );
        if (fruit.isEmpty) return 'The recipe lists ${names.join(', ')}.';
        return 'Fruit in this recipe · ${fruit.join(', ')}';
      case _Detail.remaining:
        final rest = names.where((name) {
          final supplied = suppliedIngredients(name).toSet();
          return !foods.any((food) => _satisfies(food, supplied));
        });
        if (rest.isEmpty) return 'You named every ingredient in this recipe.';
        if (foods.isEmpty) return 'The recipe lists ${rest.join(', ')}.';
        return 'Besides ${foods.join(', ')}, you’ll need ${rest.join(', ')}.';
      case _Detail.ingredient:
      case _Detail.purchase:
        final key = shoppingKey(request.food!);
        // Tahini contains sesame, but whole seeds cannot supply tahini.
        if (request._kind == _Detail.ingredient &&
            const {'sesame', 'sesame seed', 'sesame seeds'}.contains(key) &&
            names.contains('sesame tahini')) {
          return 'The recipe calls for tahini, which contains sesame.';
        }
        final matches = names.where(
          (n) => request._kind == _Detail.ingredient
              ? (recipeIncludes(n, request.food!) ||
                    (const {'broth', 'stock'}.contains(key) &&
                        n == 'vegetable broth') ||
                    (key == 'dairy' &&
                        const {
                          'butter',
                          'greek yogurt',
                          'milk',
                          'cheese',
                        }.contains(n)))
              : suppliedIngredients(n).contains(key),
        );
        if (request._kind == _Detail.purchase && matches.isNotEmpty) {
          final available = recipe.availableIngredients
              .map((i) => i.name.toLowerCase())
              .toSet();
          return [
            for (final name in matches)
              if (available.contains(name))
                'In Kitchen · $name. Check the amount before buying more.'
              else if (onList.contains(shoppingKey(name)))
                'Already on your shopping list · $name'
              else
                'Check before you shop · $name',
          ].join('\n');
        }
        if (matches.isNotEmpty) {
          return 'The recipe calls for ${matches.join(', ')}.';
        }
        return 'I don’t see it listed. Check the labels of packaged ingredients.\n\n'
            'This recipe lists ${names.join(', ')}.';
      case _Detail.listed:
        if (request.food != null) {
          final item = shoppingKey(request.food!);
          return onList.contains(item)
              ? 'Already on your shopping list · $item'
              : 'I don’t see $item on your open shopping list.';
        }
        final listed = names.where((n) => onList.contains(shoppingKey(n)));
        return listed.isEmpty
            ? 'I don’t see any of this recipe’s ingredients on your open shopping list.'
            : 'Already on your shopping list · ${listed.join(', ')}';
      case _Detail.missing:
        break;
    }
    final missing = recipe.missingIngredients.map((i) => i.name.toLowerCase());
    if (missing.isEmpty) {
      return 'All the ingredients appear in Kitchen. Check the amounts before you start.';
    }
    final listed = <String>[];
    final unlisted = <String>[];
    for (final name in missing) {
      (onList.contains(shoppingKey(name)) ? listed : unlisted).add(name);
    }
    return [
      if (unlisted.isNotEmpty) 'Check before you shop · ${unlisted.join(', ')}',
      if (listed.isNotEmpty)
        'Already on your shopping list · ${listed.join(', ')}',
    ].join('\n\n');
  }

  static const _pronouns = {'it', 'them', 'that', 'those', 'these', 'this'};

  // A future goal is not evidence of current spoilage. Safety checks run on
  // the full message before we consider removing this final time clause.
  static final _before = RegExp(
    r'^(.+?) before (?:my |our |the |these |those |this |that )?'
    r'([a-z]+(?: [a-z]+){0,3}?) (?:go(?:es)? (?:bad|off)|spoils?|expires?)$',
  );

  bool hasPastDate(Iterable<InventoryItem> items) =>
      useFirst.isNotEmpty &&
      items.any(
        (item) =>
            item.status == FreshnessStatus.expired &&
            item.quantity.isFinite &&
            item.quantity > 0 &&
            suppliedIngredients(item.displayName).any(useFirst.contains),
      );

  // Recheck an indirect teaching request only when ordinary parsing
  // produced no meal. Do not replace a constrained meal or a warning.
  static MealRequest? lesson(
    String question,
    Iterable<InventoryItem> inventory,
  ) {
    if (question.length > 160) return null;
    final text = lessonRequest(englishRequest(question));
    if (text == null) return null;
    final request = parse(text, null);
    if (request?.dishId == null) return null;
    final dish = conversationRecipes
        .where((d) => d.id == request!.dishId)
        .firstOrNull;
    if (dish == null) return null;
    final needed = dish.allIngredients.map(recipeFoodKey).toSet();
    if (inventory.any(
      (item) =>
          item.status == FreshnessStatus.expired &&
          item.quantity > 0 &&
          suppliedIngredients(item.displayName).any(needed.contains),
    )) {
      return null;
    }
    return request;
  }

  static MealRequest? parse(
    String question,
    MealRequest? last, {
    String? stockFood,
  }) {
    if (question.length > 160) return null;
    final before = _before.firstMatch(englishRequest(question));
    if (before == null) return _parse(question, last, stockFood);
    final original = _parse(before[1]!, null, stockFood);
    if (original == null) return null;
    final subject = before[2]!;
    final required = <String>{};
    if (subject == 'it' ||
        subject == 'they' ||
        subject == 'these' ||
        subject == 'those') {
      required.addAll(original.foods);
      if (required.isEmpty && stockFood != null) required.add(stockFood);
    } else {
      required.add(recipeFoodKey(subject));
    }
    // A dish name alone does not resolve "they". Preserve the named dish
    // and every ingredient or filter when the subject is unambiguous.
    if (required.isEmpty || required.any(_pronouns.contains)) return null;
    return MealRequest._(
      {...original.foods, ...required}.toList(),
      original.dinner,
      {},
      dishId: original.dishId,
      filters: original.filters,
      fromScratch: original.fromScratch,
      useFirst: required,
    );
  }

  static MealRequest? _parse(
    String question,
    MealRequest? last,
    String? stockFood,
  ) {
    final original = englishRequest(
      question,
    ).replaceFirst(RegExp(r' after all$'), '');
    if (LocalQuestionGuide.nonFoodRecipe.hasMatch(original)) return null;
    final description = methodWording(
      (localRecipeShare(original) ?? original).replaceFirst(
        RegExp(r'^(?:(?:can|could|would|will) you (?:please )?|please )'),
        '',
      ),
    );
    // The grocery normalizer strips "fresh". Keep that distinction when
    // the only available method calls for a ready-to-eat canned product.
    if (RegExp(
      r'\bfresh[ -](?:tuna|black beans?|chickpeas?|garbanzo beans?)\b',
    ).hasMatch(description)) {
      return null;
    }
    final opening = RegExp(r'^(?:could|can|may) (?:i|we) (?:get|have|see) ');
    var text = description
        .replaceFirst(RegExp(r'^just (?=show |find |give |open )'), '')
        .replaceFirst(opening, '');
    if (_next.hasMatch(text)) return last;
    text = text
        .replaceFirst(
          RegExp(
            r"^(?:(?:i|we)(?:'d like| would like| want) to|help (?:me|us)(?: to)?) (?:make|cook|prepare) (?=(?:an? |some )?(?:meal|dinner|breakfast|dish|recipe) (?:with|using|featuring) )",
          ),
          '',
        )
        .replaceFirst(
          RegExp(
            r' (?:at home|in (?:my|our|the) (?:own )?kitchen)(?=$| (?:without|with no|with|using|for breakfast|for dinner|tonight|today)\b)',
          ),
          '',
        )
        .replaceFirst(
          RegExp(
            r'\bhome[- ]?made (?=(?:meal|dish|recipe|breakfast|dinner)\b)',
          ),
          '',
        )
        .replaceFirst(RegExp(r'^forget that[,!.] '), '')
        .replaceFirst(
          RegExp(
            r"^(?:(?:i'm|we're) hungry and )?(?:i |we )?fancy (?=something )",
          ),
          'i want ',
        )
        .replaceFirst(RegExp(r'[.?] any (?:ideas|suggestions)$'), '')
        .replaceFirst(
          RegExp(r"^what(?:'s| is) a (?:good |great )?way to use up "),
          'how can i use up ',
        )
        .replaceFirst(RegExp(r'^(?:what|how) about (?=an? |some |any )'), '')
        .replaceFirst(
          RegExp(
            r'^(?:(?:show|tell|find|make|give) (?:me|us)|get (?:me|us)(?= (?:a |the )?recipe )|find|pull up|bring up|do you have) ',
          ),
          '',
        )
        .replaceFirst(
          RegExp(r"^what(?:'s| is) an? (?:good |simple |easy )?"),
          'a ',
        )
        .replaceFirst(
          RegExp(
            r"^(?:(?:i'm|we're) (?:looking for|after)|looking for|(?:i|we) feel like) ",
          ),
          '',
        )
        .replaceFirstMapped(
          RegExp(
            r'\b(?:an idea|something) for (breakfast|dinner) (?=with |using |featuring )',
          ),
          (m) => 'a ${m[1]} ',
        )
        .replaceFirst(
          RegExp(
            r'^(?:can|could|may) (?:we|i) (?:make|cook|prepare) (?=(?:an? |some )?[a-z ]+ (?:with|using|featuring) )',
          ),
          '',
        )
        .replaceFirst(
          RegExp(
            r'\ban? (?:easy|simple) (?=(?:[a-z]+ )?(?:meal|dish|recipe|dinner|breakfast)\b)',
          ),
          'a ',
        )
        .replaceFirst(
          RegExp(
            r'\bsomething (?:meatless|vegetarian) (?=with |using |from |without )',
          ),
          'a vegetarian meal ',
        )
        .replaceFirst(RegExp(r'\ba dinner recipe\b'), 'a dinner')
        .replaceFirst(RegExp(r' (?:for )?this evening$'), ' tonight')
        .replaceFirst(RegExp(r' for tonight$'), ' tonight')
        .replaceFirst(RegExp(r' for dinner (?:tonight|today)$'), ' for dinner')
        .replaceFirst(
          RegExp(
            r'^(?:(?:have you got|got|suggest|recommend) )?(?:(?:some|any) )?(?:ideas?|suggestions?) for (?=an? )',
          ),
          '',
        );
    final parsed = MealFilters.extract(text);
    if (parsed == null) return null;
    final filters = parsed.filters;
    text = parsed.text.replaceFirst(
      RegExp(r'\bideas? for breakfast (?=with |using |featuring )'),
      'breakfast ideas ',
    );
    // Drop navigation words only for title lookup. A replay still has to
    // match a complete recipe and pass the current filters and preferences.
    final title = text
        .replaceFirst(
          RegExp(r'^actually,? (?=show |open |reopen |pull up |bring up )'),
          '',
        )
        .replaceFirst(
          RegExp(r'^(?:open|reopen|show (?:me|us)|pull up|bring up) '),
          '',
        )
        .replaceFirst(
          RegExp(
            r'(?: (?:again|once more|one more time|for me|for us|instead|(?:right )?now)){1,3}$',
          ),
          '',
        )
        .replaceFirst(
          RegExp(
            r' (?:for (?:dinner|lunch|brunch|supper)(?: today)?|tonight|(?:for )?today)$',
          ),
          '',
        )
        .replaceFirst(RegExp(r'^show (?:our )?(?=.+ (?:recipe|dish)$)'), '')
        .replaceFirst(
          RegExp(
            r"^(?:i|we)(?:'d like| would like| want| need) (?:to (?:see|open) )?(?=.+ recipe$)",
          ),
          '',
        )
        .replaceFirst(_method, '')
        .replaceFirst(RegExp(r'^(?:a|an|the|your|our|my own|our own) '), '')
        .replaceFirst(RegExp(r'^home[- ]?made '), '')
        .replaceFirst(RegExp(r'^simple '), '')
        .replaceFirst(RegExp(r' (?:recipe|dish)$'), '');
    final id =
        _titles[_titleKey(title.replaceFirst(RegExp(r' from scratch$'), ''))];
    // “Tonight” is a useful dinner default for an open request, but a
    // named dish or toast can be requested at any time of day.
    final dinner =
        text.contains('dinner') ||
        (!filters.breakfast &&
            id == null &&
            text.contains('tonight') &&
            !RegExp(r'\btoast\b').hasMatch(text));
    if (id != null) {
      return MealRequest._(
        [],
        false,
        {},
        dishId: id,
        filters: filters,
        fromScratch: title.endsWith(' from scratch'),
      );
    }
    final described =
        describedDish(description) ??
        (filters.specific
            ? describedDish(
                (opening.stringMatch(description) ?? '') + parsed.text,
              )
            : null);
    if (described != null) {
      // "Avocado egg toast for dinner" explicitly chooses toast. Retain
      // the dinner filter for open requests built from ingredients alone.
      final normalized = ' ${_titleKey(description)} ';
      final explicit = _titles.entries.any(
        (entry) =>
            entry.value == described && normalized.contains(' ${entry.key} '),
      );
      return MealRequest._(
        [],
        !explicit && RegExp(r'\b(?:dinner|supper)\b').hasMatch(description),
        {},
        dishId: described,
        filters: filters,
        fromScratch: RegExp(r'\bfrom scratch\b').hasMatch(description),
      );
    }
    // Keep a full title and its additional constraints together. A title
    // match cannot silently discard an ingredient at the end of a request.
    final qualified = RegExp(
      r'^(.+?) (?:recipe )?(?:with|using|featuring) (.+)$',
    ).firstMatch(title);
    final named = qualified == null ? null : _titles[_titleKey(qualified[1]!)];
    if (named != null) text = 'recipe with ${qualified![2]}';
    if (const {
      "what's for dinner",
      'what can we have for dinner',
      'what can i have for dinner',
      'what can i cook with what i have',
      'what can i make from my fridge',
    }.contains(text)) {
      return MealRequest._([], true, {}, filters: filters);
    }
    text = text
        .replaceFirst(RegExp(r' for (?:tonight|today)$'), '')
        .replaceFirst(
          RegExp(r' (?:tonight|today|for dinner|for lunch|for supper)$'),
          '',
        )
        .replaceFirst(
          RegExp(
            r"^(?:i|we)(?: want| would like|'d like) to (?:make|cook|prepare) (?=[a-z ]+ (?:with|using|featuring) )",
          ),
          '',
        )
        .replaceFirst(
          RegExp(
            r'^(?:can|could) (?:i|we) do (?=something (?:with|using|from) )',
          ),
          '',
        )
        .replaceFirstMapped(_kind, (m) {
          final kind = switch (m[1]) {
            'tomato pasta' => 'tomato and pasta',
            'creamy pasta' => 'creamy sauce and pasta',
            final value => value!.replaceFirst(RegExp(r's$'), ''),
          };
          return 'recipe with $kind and ${m[2]}';
        })
        .replaceFirstMapped(_mealWith, (m) => 'recipe with ${m[1]}')
        .replaceFirst(
          RegExp(
            r'^(?:something|anything)(?: (?:i|we) can| to) (?:cook|make) ',
          ),
          'something ',
        )
        .replaceFirst(
          RegExp(r'^give me something to (?:cook|make) '),
          'something ',
        )
        .replaceFirstMapped(_withMore, (m) => 'recipe with ${m[1]} and ${m[2]}')
        .replaceFirstMapped(
          RegExp(r'\ba ([a-z]+(?: [a-z]+)?) recipe$'),
          (m) => 'a recipe with ${m[1]}',
        )
        .replaceFirstMapped(_intro, (m) => 'recipe with ${m[1]}')
        .replaceFirstMapped(_useUp, (m) => 'recipe with ${m[1]}');
    final match = _suggest.firstMatch(text);
    if (match == null || text.endsWith(' do') || text == 'something') {
      return null;
    }
    final subject = match[1];
    final foods = subject == null
        ? <String>[]
        : subject
              .replaceFirst(RegExp(r' on toast$'), ' and toast')
              .split(RegExp(r',\s*(?:and )?| (?:and|plus|with|&|[+]) '))
              .map(
                (food) => food
                    .replaceFirst(
                      RegExp(
                        r'^(?:a |the |my |our )?(?:tin|can) of (?=(?:tuna|chickpeas|black beans|garbanzo beans)$)',
                      ),
                      'canned ',
                    )
                    .replaceFirst(_prefix, ''),
              )
              .toList();
    if (foods.length > 4 ||
        foods.any((s) => !RegExp(r'^[a-z]+(?: [a-z]+){0,3}$').hasMatch(s))) {
      return null;
    }
    return MealRequest._(
      [
        for (final food in foods)
          if (stockFood != null && _pronouns.contains(food))
            stockFood
          else
            recipeFoodKey(food),
      ],
      dinner,
      {},
      dishId: named,
      filters: filters,
    );
  }

  ({String text, MealRequest? next}) alternative(
    RecipeSwap swap,
    List<Recipe> meals,
    UserPreferences prefs,
  ) {
    final currentDish = current(meals, prefs);
    final original = conversationRecipes
        .where((r) => r.id == currentDish?.id)
        .firstOrNull;
    if (original != null) {
      final candidates = conversationRecipes
          .where((other) => swap.related(original, other))
          .map((other) => other.id)
          .toSet();
      final requested = [
        for (final food in foods)
          if (shoppingKey(food) != swap.remove) food,
        swap.add,
      ];
      for (final meal in meals.where((r) => candidates.contains(r.id))) {
        final result = MealRequest._(
          requested,
          dinner,
          shown,
          dishId: meal.id,
          useFirst: useFirst
              .where((food) => shoppingKey(food) != swap.remove)
              .toSet(),
          filters: filters,
        ).answer([meal], prefs);
        if (result.next == null) continue;
        return (
          text:
              'I can’t verify a direct swap. Here’s a different recipe with its own cooking steps.\n\n${result.text}',
          next: result.next,
        );
      }
    }
    return (
      text:
          'I can’t verify that swap or find a matching alternative. Look for a recipe written for the new ingredient.',
      next: null,
    );
  }

  // Only suggest a different dish when two core ingredients match and
  // exactly one known extra is missing. Never drop an unknown request.
  String? _optionalExtra(Recipe meal, Set<String> ingredients) {
    if (shown.isNotEmpty || dishId != null || foods.length < 3) return null;
    final extra = foods.where((f) => !_satisfies(f, ingredients, meal.id));
    if (extra.length != 1 ||
        !const {
          'basil',
          'parsley',
          'dill',
          'cinnamon',
          'oregano',
          'paprika',
          'cumin',
          'thyme',
          'chives',
          'rosemary',
          'honey',
          'soy sauce',
          'hot sauce',
          'mustard',
          'sesame seeds',
          'maple syrup',
        }.contains(extra.single)) {
      return null;
    }
    final template = conversationRecipes
        .where((t) => t.id == meal.id)
        .firstOrNull;
    if (template == null) return null;
    final matched = template.coreIngredients.where((core) {
      final stock = recipeStock([core]);
      return foods.any((f) => _satisfies(f, stock));
    });
    return matched.length >= 2 ? extra.single : null;
  }

  ({String text, MealRequest? next, String? suggestion}) answer(
    List<Recipe> meals,
    UserPreferences prefs, {
    MethodStyle style = MethodStyle.normal,
  }) {
    if (foods.any(_pronouns.contains)) {
      return (
        text:
            'Which ingredient should I use? Name a food from your kitchen so I can look for a recipe.',
        suggestion: null,
        next: null,
      );
    }
    ({String title, String extra})? nearby;
    for (final meal in meals) {
      if (dishId != null && meal.id != dishId) continue;
      if (!filters.permits(meal)) continue;
      if (shown.contains(meal.id) ||
          (dinner && meal.tags.contains('Breakfast'))) {
        continue;
      }
      if (!includeUnmatched && meal.availableIngredients.isEmpty) continue;
      final ingredients = recipeStock(
        meal.ingredients.map((item) => item.name),
      );
      if (!ingredients.containsAll(useFirst)) continue;
      if (!foods.every((food) => _satisfies(food, ingredients, meal.id))) {
        if (nearby == null) {
          final extra = _optionalExtra(meal, ingredients);
          if (extra != null && englishDish(meal.id, prefs) != null) {
            nearby = (title: meal.title, extra: extra);
          }
        }
        continue;
      }
      final dish = englishDish(meal.id, prefs, style: style);
      if (dish == null) continue;
      final parts = dish.split('\n\n');
      final available = meal.availableIngredients.map(
        (e) => e.name.toLowerCase(),
      );
      final missing = meal.missingIngredients.map((e) => e.name.toLowerCase());
      final answer = [
        parts.first,
        if (useFirst.isNotEmpty)
          'Check the label and storage history before using these ingredients. A saved date alone can’t confirm they’re safe.',
        if (fromScratch && ingredients.contains('pasta'))
          'This method starts with pasta. It doesn’t cover making the dough.',
        if (fromScratch && ingredients.contains('bread'))
          'This method starts with bread. It doesn’t cover baking bread.',
        if (fromScratch && ingredients.contains('tortillas'))
          'Use prepared tortillas. This method doesn’t cover making the dough.',
        if (available.isNotEmpty) 'In your kitchen · ${available.join(', ')}',
        if (missing.isNotEmpty)
          'Check before you start · ${missing.join(', ')}',
        parts.last,
      ].join('\n\n');
      if (hasUnverifiedQuantity(answer)) continue;
      return (
        text: answer,
        suggestion: null,
        next: MealRequest._(
          foods,
          dinner,
          {...shown, meal.id},
          dishId: dishId,
          useFirst: useFirst,
          filters: filters,
        ),
      );
    }
    if (nearby != null) {
      return (
        text:
            'I couldn’t match every ingredient. ${nearby.title} doesn’t use ${nearby.extra}. Send the recipe name to see that version.',
        suggestion: nearby.title,
        next: null,
      );
    }
    return (
      suggestion: null,
      text: shown.isNotEmpty
          ? 'I’m out of matching ideas. Try a different ingredient.'
          : dishId != null && foods.isNotEmpty
          ? 'I couldn’t match that recipe to the requested ingredients and preferences. Try another combination.'
          : dishId != null
          ? 'That recipe doesn’t match your food preferences or cooking time. Try another dish.'
          : foods.isEmpty
          ? 'I couldn’t match your kitchen and preferences to a meal. Add groceries in Kitchen or name an ingredient to try.'
          : 'I couldn’t match a recipe to all those ingredients and your preferences. Try a different combination.',
      next: null,
    );
  }

  static bool _satisfies(String food, Set<String> ingredients, [String? dish]) {
    // Category matches narrow the reviewed recipe list only. A general fish
    // entry in Kitchen still cannot count as a specific piece of salmon.
    if (food == 'fish') {
      return ingredients.contains('salmon') ||
          ingredients.contains('canned tuna');
    }
    if (food == 'tuna' && ingredients.contains('canned tuna')) return true;
    if (food == 'soup') return dish?.endsWith('-soup') == true;
    if (food == 'salad') return dish?.endsWith('-salad') == true;
    if (food == 'salmon bowl') return dish == 'local-salmon-rice-bowl';
    if (food == 'chicken bowl') {
      return dish == 'local-chicken-avocado-rice-bowl';
    }
    if (food == 'greens') return ingredients.contains('spinach');
    if (food == 'toast') return dish == 'local-avocado-egg-toast';
    if (food == 'creamy sauce') return dish == 'local-creamy-chicken-pasta';
    if (food == 'breakfast bowl') {
      return dish == 'local-greek-yogurt-breakfast-bowl';
    }
    if (food == 'omelet' || food == 'omelette') {
      return dish == 'local-vegetable-omelette';
    }
    if (food == 'fruit') {
      return ingredients.any(
        const {'apples', 'bananas', 'berries', 'oranges'}.contains,
      );
    }
    if (food == 'salmon fillet') return ingredients.contains('salmon');
    return ingredients.contains(shoppingKey(food));
  }
}
