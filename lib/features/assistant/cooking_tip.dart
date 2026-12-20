import '../../core/models/user_preferences.dart';
import '../../core/services/recipes/recipe_diet.dart';
import 'cooking_goal.dart';
import 'english_request.dart';

/// Short, reviewed techniques. A topic requires both a named food and a
/// supported problem. Don't strip unfamiliar ingredients or restrictions.
enum CookingTip {
  // https://www.bbcgoodfood.com/recipes/9709/garlic-and-thyme-glazed-carrots
  carrot(
    'carrots, olive oil, cumin, thyme',
    'Try ground cumin and thyme on roast carrots. Toss the carrots with '
        'olive oil and the seasonings before roasting. Spread them out on '
        'the tray so the edges can brown.',
    'Cumin adds warmth and thyme brings a herbal note. If the carrots '
        'already taste sweet, the browned edges add a savoury contrast. '
        'Turn the pieces so more of the surface touches the tray.',
    r'carrots?',
    r'roast|roasted|roasting|oven',
    r'season|seasoned|seasoning|seasonings|bland|dull|flat|spices?|herbs?|flavou?rs?|flavou?rful|tastier|tasteless|boring',
    'tray headed heading which put suggest combination combinations bring life taste '
        'tastes pair add boost about right goes well some suggestions nice',
  ),
  // https://www.isabeleats.com/how-to-cook-canned-black-beans/
  // https://www.fda.gov/food/chemical-contaminants-pesticides/natural-toxins-food
  beans(
    'beans, garlic, cumin, olive oil, lime juice',
    'For canned or fully cooked beans, soften chopped garlic in olive oil, '
        'stir in ground cumin, then add the beans and heat through. Finish '
        'with lime juice. This method won’t cook dried beans.',
    'Garlic and cumin give the beans a savoury base. Stir the spices into '
        'the warm oil until fragrant, keeping the garlic from burning. '
        'Add the lime off the heat for a brighter finish.',
    r'beans',
    r'',
    r'bland|boring|dull|flat|flavou?r(?:ful|less)?|spices?|season|seasoning|seasoned|tastier|tasteless|nothing|jazz',
    'black white kidney pinto canned tinned pot plain perk boost taste bit '
        'tastes tasting toss suggestions add punch bring pair goes well which '
        'liven save find tired use',
  ),
  // https://www.bbcgoodfood.com/recipes/tasty-cottage-pie-parsnip-mash
  mash(
    'mashed potatoes, olive oil',
    'For a crisp top, spread the cooked mashed potatoes in an ovenproof '
        'dish. Drag a fork across the surface to form ridges, brush them '
        'lightly with olive oil and bake until the peaks are golden.',
    'The raised edges dry and brown faster than a flat layer. Keep the '
        'ridges distinct and watch the peaks as they colour. If the mash '
        'tops a pie, follow the recipe for cooking the filling through.',
    r'mash|mashed',
    r'potato|potatoes|pie|topping|top',
    r'golden|crisp|crispy|crispier|crunchy|crunch|crust|brown|browning|browned|pale|colou?r|soggy',
    'top topping surface bit ridges stay staying stays layer edge edges nice '
        'add peaks fork oven give finish warm pull serving',
  ),
  // https://cabotcreamery.com/blogs/recipes/simple-cheddar-cheese-sauce
  // https://www.bonappetit.com/story/tricks-for-making-sure-cheese-never-clumps-in-pasta
  cheese(
    'cheese sauce, cheddar, dairy, milk',
    'Take the sauce off the heat and whisk gently. High heat can make the '
        'cheese clump and release oil. A sauce that has already split may '
        'stay grainy. Next time, stir finely grated cheese into the warm '
        'sauce gradually, away from the burner.',
    'Let each addition melt before adding more. Finely grated cheese melts '
        'quickly, so you can keep the sauce below a boil. If the pan gets '
        'too cool, warm it gently while stirring.',
    r'cheese|cheddar|cheesy',
    r'sauce|dip|mac',
    r'grainy|grains?|gritty|sandy|clumps?|clumping|clumpy|lumps?|lumpy|curdled?|curdling|split|splitting|separate[ds]?|separating|oily|smooth|smoother|smoothly',
    'pan pot pasta macaroni bits tiny feel feels through turned heat stove '
        'burner melt melting melts adding add added after once save rescue '
        'soon secret preventing avoiding has looks look',
  ),
  // https://www.bbcgoodfood.com/howto/guide/how-thicken-soup
  tomato(
    'tomato soup, cooked white beans',
    'For creamier tomato soup, mash fully cooked white beans with a fork '
        'until smooth. Stir the mash into the soup gradually and simmer '
        'gently, stirring until it thickens.',
    'The starch in the beans gives the soup body. For a smoother texture, '
        'press the mashed beans through a sieve before stirring them in. '
        'Stop adding them when you like the texture.',
    r'tomato',
    r'soup|bisque',
    r'creamy|creamier|creaminess|smooth|smoother|silky|silkier|velvety|rich|richer|body|watery|thin|runny|thicken|thickening|thicker',
    'roasted homemade basil pot feel feels bit juice stir mix add stirred '
        'adding finish nice easy ways hob stove something texture put made spoon simmers',
  ),
  // https://www.fda.gov/food/buy-store-serve-safe-food/what-you-need-know-about-egg-safety
  // https://www.incredibleegg.org/recipe/basic-scrambled-eggs/
  egg(
    'scrambled eggs',
    'Rubbery scrambled eggs often stayed on the heat too long. Use moderate '
        'heat and gently fold the setting edges toward the middle. As soon as '
        'the eggs are fully set with no liquid egg left, move them to a plate.',
    'The hot pan keeps cooking the eggs even after you turn off the stove. '
        'Fold the curds gently as they form and serve promptly once fully set. '
        'Don’t leave them runny.',
    r'eggs?',
    r'scrambl(?:e|ed|ing)',
    r'rubber|rubbery|dry|drying|tough|chewy|soft|softer|tender|fluffy|fluffier|overcook|overcooked|overcooking',
    'breakfast morning pan skillet stove hard curds bounce bouncy frying',
  ),
  // https://www.barilla.com/en-us/help-with/pasta-kitchen-tips/how-to-cook-pasta
  pasta(
    'pasta',
    'Give the pasta room to move in boiling water. Stir as soon as it goes '
        'in, then stir regularly so the pieces separate. Have the sauce ready '
        'to toss with the pasta as soon as you drain it.',
    'Starch on the surface can make wet pasta stick together. While it’s '
        'still boiling, gently tease the strands apart with tongs. Follow the '
        'cooking directions on the package.',
    r'pasta|spaghetti|penne|macaroni|linguine|fettuccine|fusilli|rigatoni',
    r'',
    r'stick|sticks|sticky|sticking|stuck|clump|clumps|clumpy|clumping|clumped|glue|glued|separate|separated|apart',
    'boil boils boiling pot water strands pieces solid mass one another itself each other together '
        'hits drained draining drain soon pour noodles cools well',
  ),
  // https://www.mushroomcouncil.com/articles/kitchen-tip-how-to-saute-mushrooms/
  mushroom(
    'mushrooms',
    'Give the mushrooms space in a wide, hot skillet. Cook in batches if '
        'they overlap. Let the liquid evaporate and leave the slices in place '
        'until the undersides brown, then turn them.',
    'Mushrooms release moisture as they heat up. In a crowded pan it pools '
        'faster than it evaporates, so the mushrooms steam. Leave the pan '
        'uncovered and spread the mushrooms out.',
    r'mushrooms?',
    r'',
    r'brown|browning|browned|golden|sear|seared|searing|soggy|watery|water|liquid|steam|steaming|puddle',
    'pan skillet fry fried frying sauté saute sauteed sautéed sauteing '
        'sautéing stir sliced slices button white chestnut release releasing '
        'pool much lots lot sure',
  );

  const CookingTip(
    this.food,
    this.advice,
    this.detail,
    this._subject,
    this._context,
    this._problem,
    this._extra,
  );

  final String food;
  final String advice;
  final String detail;
  final String _subject;
  final String _context;
  final String _problem;
  final String _extra;

  static final _general =
      '''
a an the i me my we our us you your this that these those it its they them their
and but or in on into out up from to of for at with as so like if while when whenever before after
is are am was were be get gets getting got goes go going gone come comes came turn turns turning turned
end ends ending start starts keep keeps keeping always often really too very every time just more less
people ones little good all coming change
went back what happened about small big bit nice nicely somehow suggestions some tonight
fast home pretty helps off again anything works prevents preventing stay stays being
today dinner usual than love becomes goal aiming problem around soon
do does did can could should would how why what any there help want need trying try make making
cook cooks cooking cooked stop prevent avoid fix give giving advice tip tips trick tricks way best better
idea ideas pointers please tell show explain cause causes causing wrong doing missing instead still
'''
          .split(RegExp(r'\s+'))
          .toSet();

  static final _words = RegExp(r"^[a-zé ,.!?'-]+$");
  static final _steaming = RegExp(
    r'\b(?:(?:to|i|we|you|can|should|want|how) steam|(?:for|on) steaming) '
    r'(?:(?:my|those|the|some|these|sliced|button) ){0,3}mushrooms?\b',
  );
  static final _request = RegExp(
    r'^(?:do you have|have you got|can you give me) (?:a |any |some )?(?=tips?|advice|tricks?|pointers?)|'
    r'^any chance you (?:know|can tell me) ',
  );
  static final _avoidTexture = RegExp(
    r'\bwithout (?=(?:going |getting |turning )?(?:grainy|gritty|lumps?|clumps?|curdling|splitting|clumping|steaming)\b)',
  );
  // "My brown mushrooms" describes the food, not a request to brown it.
  static final _brownVariety = RegExp(
    r'\b(?:my|the|our|these|those|with|some|of|any|using|buy|have|use|cook|cooking|fry|frying|saute) (?:sliced )?brown (?=(?:button )?mushrooms?\b)',
  );
  static final _follow = RegExp(
    r"^(?:why(?: (?:is that|does that (?:work|help|happen)|so))?|"
    r"how (?:come|does that help)|(?:can|could) you explain(?: (?:that|why))?|"
    r"tell me more|any other tips)$",
  );

  bool _fits(UserPreferences prefs, String question) => RecipeDiet.allows(
    '$food, $question',
    diet: prefs.diet,
    exclude: prefs.excludedIngredients,
  );

  bool _matches(Set<String> words) {
    bool has(String pattern) => words.any(RegExp('^(?:$pattern)\$').hasMatch);
    if (!has(_subject) ||
        (_context.isNotEmpty && !has(_context)) ||
        !has(_problem)) {
      return false;
    }
    final topic = RegExp('^(?:$_subject|$_context|$_problem)\$');
    final extra = _extra.split(' ').toSet();
    return words.every(
      (w) => _general.contains(w) || extra.contains(w) || topic.hasMatch(w),
    );
  }

  static ({CookingTip topic, String text})? answer(
    String question,
    UserPreferences preferences, {
    CookingTip? previous,
  }) {
    if (question.length > 180) return null;
    final text = englishRequest(question)
        .replaceAll("i'd like", 'i want')
        .replaceAll("i'd love", 'i want')
        .replaceAll("that's", 'that is')
        .replaceAll("you're", 'you are')
        .replaceAll("i'm", 'i am')
        .replaceAll("what's", 'what is')
        .replaceAll("they're", 'they are')
        .replaceAll("it's", 'it is');
    if (previous != null &&
        (_follow.hasMatch(text) ||
            (previous == pasta &&
                RegExp(
                  r'^what if (?:it is|they are) already (?:stuck|clumped)$',
                ).hasMatch(text))) &&
        previous._fits(preferences, text)) {
      return (topic: previous, text: previous.detail);
    }
    if (!_words.hasMatch(text) ||
        _steaming.hasMatch(text) ||
        incompatibleCookingGoal(text)) {
      return null;
    }
    // The soup tip uses a fork and sieve. This particular equipment
    // limitation is satisfied. Keep every other restriction intact.
    final request =
        text.contains('tomato soup') || text.contains('tomato bisque')
        ? text.replaceFirst(RegExp(r' without (?:using )?a blender$'), '')
        : text;
    final words =
        request
            .replaceFirst(_request, '')
            .replaceFirst(
              RegExp(r'^how can i have (?=(?:nicely |well )?seasoned )'),
              'how can i get ',
            )
            .replaceAll('soft on top', 'soggy on top')
            .replaceFirst(
              RegExp(r"^why (?:won't|doesn't) (?=.{1,70} melt smoothly\b)"),
              'why ',
            )
            .replaceFirst(RegExp(r"^(?:i|we) have (?:some )?(?=cooked )"), '')
            .replaceFirst(
              RegExp(
                r"^i(?: have|'ve got) (?:some )?(?=tomato soup |a tray of carrots )",
              ),
              '',
            )
            .replaceFirst(_avoidTexture, 'avoid ')
            .replaceAll(_brownVariety, '')
            .split(RegExp(r'[ ,.!?-]+'))
            .map(cookingSubject)
            .toSet()
          ..remove('');
    for (final topic in values) {
      if (topic._matches(words) && topic._fits(preferences, text)) {
        return (topic: topic, text: topic.advice);
      }
    }
    return null;
  }
}
