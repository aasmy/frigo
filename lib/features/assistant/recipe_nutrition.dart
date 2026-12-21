import '../../core/services/ai/chat_recipes.dart';
import '../../core/services/ai/recipe_templates.dart';
import '../../core/services/nutrition.dart';
import 'english_request.dart';
import 'meal_answer.dart';
import 'portion_answer.dart';
import 'recipe_products.dart';

/// A recipe gives us ingredient names, never their measurements. A serving
/// or a weight for the whole dish cannot be assigned to one of its parts.
class RecipeNutrition {
  const RecipeNutrition._(
    this.dish,
    this.nutrients, [
    this._checked = const {},
    this._mentioned,
  ]);

  final RecipeTemplate dish;
  final List<Nutrient> nutrients;
  // Track names only. No prior quantity can contribute to another answer.
  final Set<String> _checked;
  // A user may be describing their own variation. The template can
  // validate the names but cannot supply any unmentioned ingredients.
  final List<String>? _mentioned;
  bool get custom => _mentioned != null;
  List<String> get _items => _mentioned ?? dish.allIngredients;
  List<String> get pending =>
      _items.where((item) => !_checked.contains(item)).toList();

  String get remaining {
    if (custom) {
      return pending.isEmpty
          ? 'That covers the ingredients you named. I can’t verify a total for your dish.'
          : 'Still unchecked from your list · ${pending.join(', ')}.';
    }
    return pending.isEmpty
        ? 'That covers the ingredients listed for ${dish.title}.'
        : 'Still unchecked for ${dish.title} · ${pending.join(', ')}.';
  }

  String get prompt {
    if (custom && pending.isEmpty) return remaining;
    if (_checked.isNotEmpty) {
      return 'I can only check ingredients separately. $remaining\n\n'
          'Send one raw ingredient with its edible weight in grams. '
          'For packaged foods, use the label.';
    }
    if (custom) {
      return 'You mentioned ${pending.join(', ')}. What’s the edible weight of each in grams? '
          'Send each raw ingredient with its weight separately. I can’t verify a total or a serving for your dish.';
    }
    return 'I can’t verify a total or a serving for ${dish.title}. '
        'What’s the edible weight of each ingredient in grams?\n\n'
        'My recipe lists ${pending.join(', ')}.\n\n'
        'Send a raw ingredient and its weight together. I can check supported '
        'foods separately. For packaged ingredients, check the label.';
  }

  static const _grams = r'([1-9][0-9]{0,3}) ?(?:g|grams?)';
  static const _food = r'(?:the |my )?(raw [a-z]+(?: [a-z]+)*?)';
  static final _first = RegExp(
    '^(?:i (?:have|weighed|measured|used) )?$_grams (?:of )?$_food'
    r'$',
  );
  static final _last = RegExp(
    '^(?:i (?:weighed|measured) )?$_food'
    r'(?::|,| (?:weighs?|weighed|is|was|are|were|at))? '
    '$_grams'
    r'$',
  );
  static const _scale = r'(?:my|the) (?:kitchen )?scales?';
  static final _display = RegExp(
    '^$_scale (?:reads?|shows?|showed|says?) $_grams for $_food'
    r'$',
  );
  static final _placed = RegExp(
    '^i put $_grams (?:of )?$_food on $_scale'
    r'$',
  );
  static final _measured = RegExp(
    '^i (?:weighed|measured) $_food and got $_grams'
    r'$',
  );

  PortionQuestion? reading(String input) {
    if (input.length > 150) return null;
    final text = englishRequest(input)
        .replaceFirst(
          RegExp(r'^(?:(?:actually,?|correction[:,]?) (?:it was )?|and )'),
          '',
        )
        .replaceFirst(RegExp(r'\bpeeled raw (?=bananas?\b)'), 'raw peeled ');
    final leading =
        _first.firstMatch(text) ??
        _display.firstMatch(text) ??
        _placed.firstMatch(text);
    final match =
        leading ?? _measured.firstMatch(text) ?? _last.firstMatch(text);
    if (match == null) return null;
    return PortionQuestion.rawIngredient(
      match[leading == null ? 1 : 2]!,
      int.parse(match[leading == null ? 2 : 1]!),
      nutrients,
    );
  }

  ({RecipeNutrition next, String text})? check(
    PortionQuestion reading,
    Nutrition data,
  ) {
    final ref = data.lookup(reading.food);
    if (ref == null || !ref.raw) return null;
    final matches = _items.where((item) => data.lookup(item)?.id == ref.id);
    if (matches.length != 1) return null;
    final answer = reading.answer(data);
    if (answer == null) return null;
    final next = RecipeNutrition._(dish, nutrients, {
      ..._checked.where((item) => item != matches.single),
      matches.single,
    }, _mentioned);
    return (
      next: next,
      text: '$answer\n\nThis covers the raw ingredient only. ${next.remaining}',
    );
  }

  static final _undo = RegExp(
    r"^(?:i (?:didn't (?:weigh|measure)|never weighed|forgot to weigh|(?:just )?(?:guessed|estimated))|"
    r"forget|ignore|discard|withdraw) (?:the |my )?(?:raw )?([a-z ]+?)(?: weight| measurement)?$",
  );
  static final _undoReading = RegExp(
    r'^(?:forget|ignore|discard|withdraw|remove|scratch) (?:the |my |that )?(?:last |previous )?(?:weight|measurement|reading|estimate) '
    r'(?:i gave (?:you )?)?for (?:the |my |that |those )?(?:raw )?([a-z ]+)$',
  );
  static final _estimate = RegExp(
    r'^(?:the |my )?raw ([a-z ]+?) (?:weighs?|weighed|is|was|were|are) '
    r'(?:about|around|roughly|approximately) [0-9]+ ?(?:g|grams?)$',
  );

  RecipeNutrition? withdrawal(String input) {
    if (input.length > 150) return null;
    final text = englishRequest(input)
        .replaceFirst(RegExp(r'^(?:actually|sorry|correction)[:,]? '), '')
        .replaceFirst(RegExp(r'^please '), '')
        .replaceFirst(
          RegExp(
            r'[,.;] (?:my|the) (?:kitchen )?scale (?:was|is) (?:broken|wrong|off)$',
          ),
          '',
        );
    final named = _undoReading.firstMatch(text);
    final String? item;
    if (RegExp(
      r'^(?:forget|ignore|discard) (?:all )?(?:those |the |my )?weights$',
    ).hasMatch(text)) {
      return RecipeNutrition._(dish, nutrients, const {}, _mentioned);
    } else if (named == null &&
        (PortionQuestion.withdrawsWeight(text) ||
            RegExp(
              r'^i (?:just )?(?:guessed|estimated)(?: it| that)?$',
            ).hasMatch(text))) {
      // Insertion order is the most recent explicit reading for each item.
      item = _checked.lastOrNull;
    } else {
      final name =
          (named ?? _undo.firstMatch(text) ?? _estimate.firstMatch(text))?[1];
      if (name == null) return null;
      item = _items
          .where(
            (food) => food == name || food == '${name}s' || food == '${name}es',
          )
          .firstOrNull;
      if (item == null) return null;
    }
    return RecipeNutrition._(
      dish,
      nutrients,
      {..._checked}..remove(item),
      _mentioned,
    );
  }

  static final _status = RegExp(
    r"^(?:what(?:'s| is| are| ingredients are) (?:still )?(?:missing|left|unchecked)(?: to weigh)?|"
    r"is there anything left to weigh|(?:and |can you give me |what(?:'s| is) )?(?:the )?total(?: now)?|"
    r"i (?:don't have|have no|haven't got) (?:a )?(?:kitchen )?scales?)$",
  );
  // Only hold context on a weight statement. A new question, command
  // or nutrient request must get a chance to start its own task.
  static final _statement = RegExp(
    r'^(?:(?:and|actually|about|around|roughly|approximately|correction)[:,]? )?'
    r'(?:i (?:also )?(?:measured|weighed|have) )?'
    r'(?:[a-z ]{1,65} )?[0-9]+(?:\.[0-9]+)? ?(?:g|grams?|kg|oz|ounces?)\b',
  );
  static final _different = RegExp(
    r'\b(?:how|what|where|can|could|should|does|is there|buy|add|cook|'
    r'make|show|give|check|recipe|need|use|instead|swap)\b|\b'
    '$_field'
    r'\b',
  );

  static bool _waiting(String text) =>
      _undoReading.hasMatch(text) ||
      _bare.hasMatch(text) ||
      _status.hasMatch(text) ||
      pausesRequest(text, weighing: true) ||
      (_statement.hasMatch(text) && !_different.hasMatch(text));

  static const _field =
      r'(?:calories|calorie count|energy|kcal|protein|carbs|carbohydrates|fat|'
      r'fib(?:er|re)|potassium|sodium|macros|nutrition(?:al)?(?: facts| information| breakdown)?)';
  static const _fields = '($_field(?: (?:and|&) $_field)*)';
  static final _lead = RegExp(
    r'^(?:(?:can|could|would|will) you (?:please )?)?'
    r'(?:(?:show|give|tell) (?:me|us)|calculate|work out|check|'
    r'(?:can|could|may) (?:i|we) (?:see|have|get)) ',
  );
  static final _ask = RegExp(
    r"^(?:(?:what(?:'s| is| are)|how many|how much) )?(?:the )?"
    '$_fields'
    r'(?: content)?(?: (?:is|are|would be)(?: there)?| would there be)?'
    r'(?: per (?:serving|portion))?(?: (?:in|of|for) (.+))?$',
  );
  static final _contains = RegExp(
    '^how (?:much|many) $_fields (?:does|do) (.+?) (?:have|contain)'
    r'$',
  );
  static final _would = RegExp(
    '^what would (?:the )?$_fields(?: content)? be (?:for|in|of) (.+)'
    r'$',
  );
  static final _serving = RegExp(
    r'^(?:(?:a|one|my|the) (?:serving|portion|plate|bowl) of |'
    r'[0-9]+(?:\.[0-9]+)? ?(?:grams?|g|kg|ounces?|oz)(?: of)? )',
  );
  static final _bare = RegExp(
    r"^(?:(?:it|they|this|that|(?:the|my) (?:whole )?(?:dish|meal|batch|portion|bowl|serving)) "
    r"(?:weighs?|is|are|weighed|was|were) )?(?:about )?"
    r"[0-9]+(?:\.[0-9]+)?(?: ?(?:grams?|g|kg|ounces?|oz))?(?: in total| total| altogether)?$",
  );

  static final _custom = RegExp(
    r'^([a-z& -]+?) (?:made with|with|using|containing) ([a-z, ]+)$',
  );

  static List<String>? _mentionedItems(RecipeTemplate dish, String list) {
    final items = <String>[];
    for (final text in list.split(RegExp(r', (?:and )?| and '))) {
      final name = text.replaceFirst(RegExp(r'^raw '), '');
      final known = dish.allIngredients.where(
        (food) => food == name || food == '${name}s' || food == '${name}es',
      );
      if (known.length != 1 || items.contains(known.single)) return null;
      items.add(known.single);
    }
    return items.length >= 2 ? List.unmodifiable(items) : null;
  }

  static RecipeNutrition? parse(
    String input,
    MealRequest? previous,
    RecipeNutrition? current,
  ) {
    if (input.length > 180) return null;
    final text = englishRequest(input);
    if (current != null && _waiting(text)) return current;
    final body = text
        .replaceFirst(RegExp(r'^and '), '')
        .replaceFirst(_lead, '')
        .replaceFirst(
          RegExp(
            r' (?:per (?:serving|portion)|for (?:my |our )?(?:dinner|lunch|breakfast)|tonight|today)$',
          ),
          '',
        );
    final match =
        _contains.firstMatch(body) ??
        _would.firstMatch(body) ??
        _ask.firstMatch(body);
    if (match == null) return null;
    final description = (match[2] ?? 'it')
        .replaceFirst(_serving, '')
        .replaceFirst(RegExp(r'^(?:a |my |the )?homemade '), '');
    final list = _custom.firstMatch(description);
    final name = list == null
        ? description
        : list[1]!.replaceFirst(
            RegExp(r'^(?:an? |my |our |the )?omelet(?:te)?$'),
            'vegetable omelette',
          );
    final last = current?.dish.id ?? previous?.shown.lastOrNull;
    final String? id;
    if (const {'this dip', 'that dip', 'the dip'}.contains(name)) {
      if (!dipRecipes.contains(last)) return null;
      id = last;
    } else if (const {
      'it',
      'this',
      'that',
      'this recipe',
      'that recipe',
      'the recipe',
      'this dish',
      'that dish',
      'this meal',
      'that meal',
    }.contains(name)) {
      id = last;
    } else {
      final plain = name.replaceFirst(RegExp(r'^(?:this|that) '), '');
      final exact = MealRequest.resolveTitle(plain, null);
      if (exact != null || name == plain) {
        id = exact;
      } else {
        if (!const {
          'salad',
          'soup',
          'smoothie',
          'sandwich',
          'bowl',
          'omelette',
          'curry',
          'pancakes',
          'tacos',
          'quesadilla',
          'risotto',
        }.contains(plain)) {
          return null;
        }
        final prior = conversationRecipes
            .where((item) => item.id == last)
            .firstOrNull;
        if (prior == null || !prior.title.toLowerCase().endsWith(' $plain')) {
          return null;
        }
        id = last;
      }
    }
    if (id == null) return null;
    final dish = conversationRecipes.where((d) => d.id == id).firstOrNull;
    if (dish == null) return null;
    final same = current?.dish.id == id && list == null;
    final items = list != null
        ? _mentionedItems(dish, list[2]!)
        : (same ? current?._mentioned : null);
    if (list != null && items == null) return null;
    final nutrients = <Nutrient>{};
    for (final name in match[1]!.split(RegExp(r' (?:and|&) '))) {
      nutrients.addAll(switch (name) {
        'calories' ||
        'calorie count' ||
        'energy' ||
        'kcal' => [Nutrient.energy],
        'carbohydrates' => [Nutrient.carbs],
        'fibre' => [Nutrient.fiber],
        'macros' => [Nutrient.protein, Nutrient.carbs, Nutrient.fat],
        _ when name.startsWith('nutrition') => Nutrient.values,
        _ => [Nutrient.values.byName(name)],
      });
    }
    return RecipeNutrition._(
      dish,
      List.unmodifiable(nutrients),
      same ? current!._checked : const {},
      items,
    );
  }
}
