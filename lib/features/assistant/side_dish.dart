import '../../core/models/recipe.dart';
import '../../core/models/user_preferences.dart';
import 'english_request.dart';
import 'meal_answer.dart';
import 'meal_filters.dart';
import 'specialist_preview.dart';

// Recommendations refer to reviewed methods. A saved preference or a
// restriction from the current conversation can veto any of them.
enum _Side {
  cucumber(
    'chat-cucumber-salad',
    'The lemon and dill give it a bright, crisp contrast.',
  ),
  chickpea(
    'chat-chickpea-salad',
    'The cucumber adds crunch and the lemon dressing keeps it fresh.',
  ),
  tomato('chat-tomato-soup', 'The warm, tangy soup works well between bites.'),
  cheese('chat-cheese-quesadilla', 'Cut it into wedges for dipping.'),
  pancakes(
    'chat-banana-pancakes',
    'The warm pancakes go well with a cool, creamy breakfast.',
  ),
  yogurt(
    'local-greek-yogurt-breakfast-bowl',
    'The fruit and tangy yogurt bring a cool contrast.',
  ),
  oats('chat-overnight-oats', 'The chilled oats add a creamy texture.'),
  avocado(
    'chat-guacamole',
    'The lime and creamy avocado make a bright topping.',
  ),
  tacos(
    'chat-black-bean-tacos',
    'Spoon the dip over the beans just before serving.',
  ),
  hummus(
    'chat-hummus',
    'The smooth chickpea dip contrasts with the crisp cucumber.',
  );

  const _Side(this.id, this.reason);
  final String id;
  final String reason;
}

List<_Side> _pairings(String id) => switch (id) {
  'local-vegetable-omelette' ||
  'local-avocado-egg-toast' ||
  'chat-tuna-sandwich' => const [_Side.tomato, _Side.cucumber],
  'local-one-pan-chicken-vegetables' ||
  'local-tomato-spinach-pasta' ||
  'chat-garlic-spaghetti' => const [_Side.chickpea, _Side.cucumber],
  'local-greek-yogurt-breakfast-bowl' ||
  'chat-spinach-banana-smoothie' => const [_Side.pancakes, _Side.oats],
  'chat-banana-pancakes' || 'chat-overnight-oats' => const [_Side.yogurt],
  'chat-tomato-soup' => const [_Side.cheese, _Side.chickpea],
  'chat-chickpea-salad' => const [_Side.tomato],
  'chat-cucumber-salad' => const [_Side.hummus, _Side.tomato],
  'chat-guacamole' => const [_Side.tacos],
  'chat-black-bean-tacos' ||
  'chat-cheese-quesadilla' => const [_Side.avocado, _Side.cucumber],
  'local-chicken-avocado-rice-bowl' ||
  'local-creamy-chicken-pasta' ||
  'local-salmon-rice-bowl' ||
  'chat-red-lentil-soup' ||
  'chat-hummus' ||
  'chat-mushroom-risotto' ||
  'chat-chicken-curry' ||
  'chat-egg-fried-rice' => const [_Side.cucumber, _Side.chickpea],
  _ => const [],
};

class SideDish {
  const SideDish._(this.main, this.filters);
  final String main;
  final MealFilters filters;

  static final _intro = RegExp(
    r"^(?:(?:can|could|would) you |please |tell (?:me|us) |any ideas for )?"
    r"(?:(?:what|which)(?: else| side(?: dish)?)? "
    r"(?:(?:can|could|do|should|would) (?:i|we|you) |to |would )?"
    r"(?:(?:recommend|suggest|like to) )?(?:(?:cook|make|have) to )?"
    r"(?:(?:go(?:es)?|pair|serve|serving|have|eat|put on the side)"
    r"(?: well| nicely| best)? (?:with|alongside)|(?:suggest|recommend) with)|"
    r"what(?:'s| is) good with|"
    r"(?:what(?:'s| is)|do you know|suggest|recommend) "
    r"(?:(?:a|any) )?(?:good |simple )?(?:side(?: dish)?|something|dish|recipe)"
    r"(?: to (?:go|serve|have))? (?:for|with|alongside)) ",
  );
  static final _end = RegExp(
    r' (?:for (?:dinner|lunch|supper|breakfast)(?: tonight| today)?|at dinner|tonight|today|this (?:morning|evening))$',
  );

  static SideDish? parse(String question, MealRequest? previous) {
    if (question.length > 180) return null;
    final text = englishRequest(question);
    final match = _intro.firstMatch(text);
    if (match == null) return null;
    final target = text.substring(match.end).replaceFirst(_end, '');
    final reference = const {
      'it',
      'this',
      'that',
      'this dish',
      'that recipe',
    }.contains(target);
    final id = reference
        ? previous?.shown.lastOrNull
        : MealRequest.titleId(
            target.replaceFirst(RegExp(r'^(?:a|an|the|my) '), ''),
          );
    if (id == null) return null;
    return SideDish._(
      id,
      previous?.shown.lastOrNull == id
          ? previous!.filters
          : const MealFilters(),
    );
  }

  ({String text, MealRequest? side, String? example}) answer(
    List<Recipe> meals,
    UserPreferences prefs,
  ) {
    Recipe? allowed(String id) {
      if (englishDish(id, prefs) == null) return null;
      return meals
          .where((meal) => meal.id == id && filters.permits(meal))
          .firstOrNull;
    }

    final dish = allowed(main);
    if (dish == null) {
      return (
        text:
            'That dish doesn’t match your current preferences. Try another main dish.',
        side: null,
        example: null,
      );
    }
    _Side? pick;
    Recipe? choice;
    for (final option in _pairings(main)) {
      final recipe = allowed(option.id);
      if (recipe == null) continue;
      if (choice == null ||
          recipe.availabilityRatio > choice.availabilityRatio) {
        pick = option;
        choice = recipe;
      }
    }
    if (choice == null || pick == null) {
      return (
        text:
            'I couldn’t find a side for ${dish.title} that fits your current preferences.',
        side: null,
        example: null,
      );
    }
    return (
      text: 'Try ${choice.title} with ${dish.title}. ${pick.reason}',
      side: MealRequest.selected(choice.id, filters),
      example: 'How do I make ${choice.title}?',
    );
  }
}
